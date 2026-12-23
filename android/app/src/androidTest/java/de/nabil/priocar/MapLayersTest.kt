package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.graphics.PointF
import android.graphics.RectF
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.FillExtrusionLayer
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.abs

/**
 * Run with -e mapLayers true on a networked emulator. One real map switches
 * modes at runtime. Pull the PNGs in cache/map-layers for visual inspection.
 * Keep the other captures available even if a live provider is unavailable.
 */
@RunWith(AndroidJUnit4::class)
class MapLayersTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val directory = File(app.cacheDir, "map-layers")
    private val problems = mutableListOf<String>()
    private lateinit var road: NativeRoad
    private lateinit var map: MapLibreMap
    private lateinit var reader: ImageReader
    private val events = object : RoadEvents {
        override fun gesture() = Unit
        override fun choose(lat: Double, lon: Double) = Unit
        override fun failure() { problems += "MapLibre reported a loading failure" }
        override fun loaded() = Unit
    }

    private fun <T> main(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return checkNotNull(result).getOrThrow()
    }

    private fun findMap(view: View): MapView? {
        if (view is MapView) return view
        if (view is ViewGroup) for (i in 0 until view.childCount) {
            findMap(view.getChildAt(i))?.let { return it }
        }
        return null
    }

    private fun rendered(layer: String): Boolean {
        val area = RectF(0f, 0f, reader.width.toFloat(), reader.height.toFloat())
        return map.queryRenderedFeatures(area, layer).isNotEmpty()
    }

    private fun show(id: String, frame: RoadFrame, ready: (Style) -> Boolean): IntArray {
        Log.i(TAG, "Switching to $id")
        val camera = checkNotNull(frame.camera)
        main { road.render(frame) }
        val deadline = SystemClock.uptimeMillis() + 30000
        var ok = false
        while (SystemClock.uptimeMillis() < deadline) {
            reader.acquireLatestImage()?.close()
            ok = main {
                if (!::map.isInitialized) return@main false
                val style = map.style ?: return@main false
                val current = map.cameraPosition
                val target = current.target ?: return@main false
                style.isFullyLoaded &&
                    abs(target.latitude - camera.target.lat) < .0001 &&
                    abs(target.longitude - camera.target.lon) < .0001 &&
                    abs(current.tilt - camera.tilt) < .5 &&
                    abs(current.zoom + 1.0 - camera.zoom) < .1 &&
                    ready(style)
            }
            if (ok) break
            SystemClock.sleep(160)
        }
        if (!ok) {
            problems += "$id did not finish loading"
            Log.w(TAG, "$id timed out, camera and available layers: " + main {
                if (!::map.isInitialized) "no map" else map.cameraPosition.toString() +
                    " / " + map.style?.layers?.map { it.id } + " / mesh=" + road.hasTerrainMesh
            })
        }
        return capture(id)
    }

    private fun capture(id: String): IntArray {
        // Wait for raster fades, symbol placement and GL composition, then read
        // the composed display, including content outside the MapLibre texture.
        val until = SystemClock.uptimeMillis() + 2000
        val pixels = ByteBuffer.allocateDirect(reader.width * reader.height * 4)
        var received = false
        while (SystemClock.uptimeMillis() < until) {
            main { road.view.invalidate() }
            SystemClock.sleep(95)
            reader.acquireLatestImage()?.use { frame ->
                val plane = frame.planes.first()
                check(plane.pixelStride == 4)
                val data = plane.buffer
                val base = data.position()
                pixels.clear()
                repeat(reader.height) { y ->
                    val start = base + y * plane.rowStride
                    data.limit(start + reader.width * 4)
                    data.position(start)
                    pixels.put(data)
                }
                pixels.flip()
                received = true
            }
        }
        check(received) { "No display output for $id" }
        val bitmap = Bitmap.createBitmap(reader.width, reader.height, Bitmap.Config.ARGB_8888)
        return try {
            bitmap.copyPixelsFromBuffer(pixels)
            val file = File(directory, "$id.png")
            file.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
            val sampled = IntArray(reader.width / 4 * (reader.height / 4)) { i ->
                bitmap.getPixel((i % (reader.width / 4)) * 4, (i / (reader.width / 4)) * 4)
            }
            if (sampled.toSet().size < 50) problems += "Blank or incomplete display in $id"
            Log.i(TAG, "Wrote $file")
            sampled
        } finally { bitmap.recycle() }
    }

    private fun compare(label: String, off: IntArray, on: IntArray) {
        val changed = off.indices.count { off[it] != on[it] }
        Log.i(TAG, "$label changed $changed of ${off.size} sampled pixels")
        if (changed < off.size / 500) problems += "No visible change for $label"
    }

    private fun scenes() {
        val hamburg = RoadPoint(53.55125, 9.99285)
        val streets = RoadFrame(RoadCamera(hamburg, 14.45, 0.0, 0.0, false, false),
            emptyList(), emptyList())
        val before = show("hamburg-traffic-off", streets) {
            it.getLayer("traffic-flow") == null && rendered("street")
        }
        val after = show("hamburg-traffic-on", streets.copy(traffic = true)) {
            it.getLayer("traffic-flow") != null && rendered("traffic-flow")
        }
        compare("live traffic", before, after)

        val townHall = RoadCamera(RoadPoint(53.55044, 9.99204), 18.4, 321.0, 49.0, false, false)
        show("hamburg-satellite", streets.copy(camera = townHall, satellite = true, buildings3d = true)) {
            it.getLayer("traffic-flow") == null && it.getLayer("orthophoto") != null &&
                it.getLayer("buildings") is FillExtrusionLayer &&
                it.getLayer("photo-roofs") != null && rendered("photo-roofs")
        }

        // Look south from Eibsee towards Zugspitze, with a low elevation anchor.
        val lake = RoadPoint(47.45282, 10.97967)
        val flat = RoadCamera(lake, 13.65, 173.0, 0.0, false, false)
        val pitched = flat.copy(tilt = 56.0)
        fun dem(style: Style): Boolean {
            val ground = TerrainGrid.elevation(lake.lat, lake.lon)
            return style.getLayer(TerrainStyle.LAYER) != null && style.getLayer("orthophoto") == null &&
                ground != null && ground in 700.0..1700.0
        }
        val topDown = show("alps-terrain-flat", streets.copy(camera = flat, terrain = true)) {
            dem(it) && !road.hasTerrainMesh
        }
        val raised = show("alps-terrain-pitched", streets.copy(camera = pitched, terrain = true)) {
            val summit = TerrainGrid.elevation(47.421, 10.985) ?: 0.0
            val relief = road.relief
            dem(it) && road.hasTerrainMesh && summit > 2400 && (1..8).any { row ->
                val p = PointF(reader.width * .5f, reader.height * row * .1f)
                abs(relief.project(p).y - p.y) > 4f
            }
        }
        compare("camera pitch", topDown, raised)
        // Test-only comparison: hold camera, style, hillshade and source tiles
        // constant. Remove only the elevation pass after capturing the real UI.
        main { road.relief.enable(false) }
        val flatSurface = show("alps-pitched-no-mesh", streets.copy(camera = pitched, terrain = true)) {
            dem(it) && !road.hasTerrainMesh
        }
        compare("elevation alone", flatSurface, raised)
        Log.i(TAG, "Eibsee=${TerrainGrid.elevation(lake.lat, lake.lon)} m, " +
            "Zugspitze=${TerrainGrid.elevation(47.421, 10.985)} m")

        // Return to a detailed landmark after the long-distance camera move.
        // The GL map must survive reattaching and then dropping the relief pass.
        main { road.relief.enable(true) }
        val harbour = RoadCamera(RoadPoint(53.54186, 9.98472), 18.0, 29.0, 56.0, false, false)
        val city = streets.copy(camera = harbour, buildings3d = true)
        show("hamburg-terrain", city.copy(terrain = true)) {
            it.getLayer(CityLandmarks.ID) != null && it.getLayer("terrain-surface") != null &&
                road.hasTerrainMesh && rendered("buildings")
        }
        show("hamburg-street", city) {
            it.getLayer(CityLandmarks.ID) != null && it.getLayer("terrain-surface") == null &&
                !road.hasTerrainMesh && rendered("buildings")
        }
    }

    // Ordinary vector buildings, including densely packed blocks and towers
    // far outside the custom landmark coverage. No Hamburg geometry is needed.
    private fun cityBlocks() {
        fun block(id: String, lat: Double, lon: Double, angle: Double, dark: Boolean) {
            val center = RoadPoint(lat, lon)
            val camera = RoadCamera(center, 17.65, angle, 56.0, false, false)
            val frame = RoadFrame(camera, emptyList(), emptyList())
            main { road.appearance(dark) }
            val model = show("$id-3d", frame) {
                rendered("buildings") && (rendered("local") || rendered("street"))
            }
            val plain = show("$id-flat", frame.copy(buildings3d = false)) {
                !rendered("buildings") && rendered("footprints") && rendered("road-names")
            }
            compare(id, plain, model)
        }
        block("berlin", 52.51325, 13.389, 303.0, false)
        block("frankfurt", 50.1114, 8.673, 155.0, true)
        block("paris", 48.8664, 2.333, 52.0, false)
        block("manhattan", 40.7485, -73.9853, 74.0, false)
    }

    private fun reliefGallery() {
        val args = InstrumentationRegistry.getArguments()
        fun scene(id: String, lat: Double, lon: Double, z: Double, bearing: Double, tilt: Double = 58.0) {
            val p = RoadPoint(lat, lon)
            val camera = RoadCamera(p, z, bearing, tilt, false, false)
            val frame = RoadFrame(camera, emptyList(), emptyList(), terrain = true)
            show(id, frame) {
                TerrainGrid.elevation(lat, lon) != null && (tilt == 0.0 || road.hasTerrainMesh) &&
                    rendered("elevation-lines")
            }
        }
        if (args.getString("terrainFilm") != null) {
            val a = args.getString("terrainFilm")!!.split(",").map { it.toDouble() }
            val (lat, lon, zoom, angle, maxTilt) = a
            val frames = (maxTilt * 2).toInt() + 1
            require(frames in 2..121)
            scene("summit",lat,lon,zoom,angle,maxTilt)
            scene("flat",lat,lon,zoom,angle,0.0)
            val folder = File(app.cacheDir, "relief-tilt")
            folder.mkdirs()
            repeat(frames) { i ->
                val t = maxTilt * i / (frames - 1)
                val camera = RoadCamera(RoadPoint(lat,lon),zoom,angle,t,false,false)
                main { road.render(RoadFrame(camera, emptyList(), emptyList(), terrain = true)) }
                fun snap(): Bitmap {
                    val gate = java.util.concurrent.CountDownLatch(1)
                    var capture: Bitmap? = null
                    main { map.snapshot { image -> capture = image; gate.countDown() } }
                    val deadline = SystemClock.uptimeMillis() + 5000
                    while (!gate.await(20, java.util.concurrent.TimeUnit.MILLISECONDS)) {
                        reader.acquireLatestImage()?.close()
                        check(SystemClock.uptimeMillis() < deadline)
                    }
                    return checkNotNull(capture)
                }
                snap().recycle()
                SystemClock.sleep(45)
                val image = snap()
                File(folder, i.toString().padStart(3, '0') + ".jpg").outputStream().use {
                    check(image.compress(Bitmap.CompressFormat.JPEG, 98, it))
                }
                image.recycle()
            }
        } else {
            scene("pass-flat", 46.5286, 10.4657, 14.52, 0.0, 0.0)
            scene("pass-west", 46.5286, 10.4657, 14.52, 234.0, 50.0)
            scene("pass-high", 46.5286, 10.4657, 14.52, 234.0)
            scene("bends", 46.5278, 10.4641, 14.38, 276.0, 52.0)
            scene("slope", 46.5297, 10.461, 14.05, 238.0, 52.0)
            scene("summit-flat", 46.529, 10.461, 13.42, 0.0, 0.0)
            main { road.appearance(true) }
            scene("pass-night", 46.5286, 10.4657, 14.52, 234.0, 50.0)
            main { road.appearance(false) }
            scene("eibsee", 47.4478, 10.97967, 13.87, 173.0, 50.0)
            scene("ridge", 47.4440, 10.97967, 13.49, 158.0, 53.0)
            scene("alps", 47.4380, 10.97967, 13.38, 168.0, 52.0)
            scene("furka", 46.5764, 8.398, 14.67, 94.0, 50.0)
        }
    }

    @Test fun liveMapLayers() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("mapLayers") == "true")
        check(directory.isDirectory || directory.mkdirs())
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        val args = InstrumentationRegistry.getArguments()
        val gallery = args.getString("terrainGallery") == "true" || args.getString("terrainFilm") != null
        reader = ImageReader.newInstance(if (gallery) 1440 else 1280, if (gallery) 900 else 800,
            PixelFormat.RGBA_8888, 3)
        reader.use {
            val display = checkNotNull(manager.createVirtualDisplay(
                "PrioCar layers", reader.width, reader.height, 240, reader.surface, flags))
            var window: Presentation? = null
            try {
                main {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    road = NativeRoad(presentation.context, events, night = false)
                    checkNotNull(findMap(road.view)).getMapAsync { map = it }
                    presentation.setContentView(road.view)
                    presentation.show()
                    road.start()
                    road.resume()
                }
                when {
                    gallery -> reliefGallery()
                    args.getString("cityBlocks") == "true" -> cityBlocks()
                    else -> scenes()
                }
            } finally {
                try {
                    main {
                        if (::road.isInitialized) {
                            road.pause()
                            road.stop()
                            road.destroy()
                        }
                        window?.dismiss()
                    }
                } finally { display.release() }
            }
        }
        check(problems.isEmpty()) { problems.joinToString() }
    }

    companion object { private const val TAG = "MapLayersTest" }
}
