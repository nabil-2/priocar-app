package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.graphics.PointF
import android.graphics.RectF
import android.hardware.display.DisplayManager
import android.media.Image
import android.media.ImageReader
import android.os.SystemClock
import android.util.Log
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.log2
import kotlin.math.roundToInt

/**
 * Run with -e cameraPins true on a networked emulator. Add -e cameraGallery true
 * for day/night captures, route-only plates and artwork in cache/camera-pins.
 * All reports are simulated. The route follows Jungfernstieg and Ballindamm
 * in Hamburg (street geometry © OpenStreetMap contributors).
 */
@RunWith(AndroidJUnit4::class)
class CameraPinsTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val folder = File(app.cacheDir, "camera-pins")
    private val failed = AtomicBoolean()
    private lateinit var road: NativeRoad
    private lateinit var map: MapLibreMap
    private lateinit var reader: ImageReader
    private val density get() = road.view.resources.displayMetrics.density
    private var viewport = false
    private val events = object : RoadEvents {
        override val watchBounds get() = viewport
        override fun gesture() = Unit
        override fun choose(lat: Double, lon: Double) = Unit
        override fun loaded() = Unit
        override fun failure() { failed.set(true) }
    }

    private val route = listOf(
        RoadPoint(53.554561, 9.990370), RoadPoint(53.554488, 9.990429),
        RoadPoint(53.554370, 9.990687), RoadPoint(53.554223, 9.990966),
        RoadPoint(53.553815, 9.991583), RoadPoint(53.552955, 9.992908),
        RoadPoint(53.552464, 9.993793), RoadPoint(53.552282, 9.994088),
        RoadPoint(53.552165, 9.994351), RoadPoint(53.552114, 9.994485),
        RoadPoint(53.552037, 9.994587), RoadPoint(53.552037, 9.994753),
        RoadPoint(53.552082, 9.995000), RoadPoint(53.552260, 9.995493),
        RoadPoint(53.552933, 9.996582), RoadPoint(53.553258, 9.997124),
        RoadPoint(53.553952, 9.998245), RoadPoint(53.554510, 9.999145)
    )

    private fun <T> main(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return checkNotNull(result).getOrThrow()
    }

    private fun save(bitmap: Bitmap, id: String) {
        File(folder, "$id.png").outputStream().buffered().use {
            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
    }

    // Read the composed virtual screen. A MapLibre snapshot omits Android overlays.
    private fun save(frame: Image, id: String) {
        val plane = frame.planes.first()
        val src = plane.buffer.duplicate()
        val base = src.position()
        val bytes = ByteBuffer.allocateDirect(frame.width * frame.height * 4)
        repeat(frame.height) { y ->
            val start = base + y * plane.rowStride
            src.limit(start + frame.width * 4).position(start)
            bytes.put(src)
        }
        val bitmap = Bitmap.createBitmap(frame.width, frame.height, Bitmap.Config.ARGB_8888)
        try {
            bytes.flip()
            bitmap.copyPixelsFromBuffer(bytes)
            save(bitmap, id)
        } finally { bitmap.recycle() }
    }

    private fun waitForMap(camera: RoadCamera, theme: String, gallery: Boolean) {
        val end = SystemClock.uptimeMillis() + 35000
        var readySince = 0L
        while (SystemClock.uptimeMillis() < end) {
            reader.acquireLatestImage()?.close()
            check(!failed.get()) { "MapLibre failed to load $theme" }
            val ready = main {
                if (!::map.isInitialized || map.style?.isFullyLoaded != true) return@main false
                val current = map.cameraPosition
                val target = current.target ?: return@main false
                val area = RectF(0f, 0f, reader.width.toFloat(), reader.height.toFloat())
                abs(current.zoom + 1 - camera.zoom) < .02 &&
                    abs(current.tilt - camera.tilt) < .2 &&
                    abs(target.latitude - camera.target.lat) < .00002 &&
                    abs(target.longitude - camera.target.lon) < .00002 &&
                    // This scene intentionally disables buildings. The
                    // pavement stays solid and the translucent roof stroke must be off.
                    map.queryRenderedFeatures(area, "pavement-route").isNotEmpty() &&
                    map.queryRenderedFeatures(area, "route").isEmpty() &&
                    map.queryRenderedFeatures(area, "street").isNotEmpty() &&
                    map.queryRenderedFeatures(area, "road-names").isNotEmpty()
            }
            if (!ready) readySince = 0
            else if (readySince == 0L) readySince = SystemClock.uptimeMillis()
            else if (SystemClock.uptimeMillis() - readySince > 1000) {
                if (!gallery) return
                main { road.view.invalidate() }
                SystemClock.sleep(120)
                reader.acquireLatestImage()?.use { save(it, "$theme-map"); return }
            }
            SystemClock.sleep(90)
        }
        error("Timed out waiting for $theme streets, names and route")
    }

    // Match the red centre of mass to the source bitmap. This excludes the
    // shadow and white rim without assuming a particular triangle thickness.
    private fun redWeight(r: Int, g: Int, b: Int): Int =
        if (r > 154) (r - maxOf(g, b) - 72).coerceAtLeast(0) else 0

    private data class Target(val icon: String, val anchor: PointF, val size: Int,
                              val red: Int, val expectedX: Float, val expectedY: Float)
    private data class Sample(val time: Long, val lift: Float)

    private fun target(pin: RoadPin, at: PointF, bitmap: Bitmap): Target {
        check(pin.anchor == RoadAnchor.BOTTOM)
        var weight = 0
        var sx = 0L
        var sy = 0L
        for (y in 0 until bitmap.height) for (x in 0 until bitmap.width) {
            val p = bitmap.getPixel(x, y)
            if ((p ushr 24) < 160) continue
            val w = redWeight(p ushr 16 and 255, p ushr 8 and 255, p and 255)
            weight += w
            sx += x * w
            sy += y * w
        }
        check(weight > 0) { "No red artwork for ${pin.icon}" }
        return Target(pin.icon, at, bitmap.width, weight,
            at.x - bitmap.width / 2f + sx.toFloat() / weight,
            at.y - bitmap.height + sy.toFloat() / weight)
    }

    private fun displacement(frame: Image, target: Target): Float? {
        val plane = frame.planes.first()
        check(plane.pixelStride == 4)
        val data = plane.buffer
        val base = data.position()
        val x0 = (target.anchor.x - target.size / 2f).roundToInt()
        val y0 = target.anchor.y.roundToInt() - target.size
        val pad = (density * 6).roundToInt()
        check(x0 >= 1 && x0 + target.size < frame.width && y0 >= pad &&
            y0 + target.size < frame.height) { "${target.icon} outside viewport at ${target.anchor}" }
        var weight = 0
        var sx = 0L
        var sy = 0L
        for (y in y0 - pad..y0 + target.size) {
            var offset = base + y * plane.rowStride + (x0 - 1) * 4
            for (x in x0 - 1..x0 + target.size) {
                val w = redWeight(data.get(offset).toInt() and 255,
                    data.get(offset + 1).toInt() and 255, data.get(offset + 2).toInt() and 255)
                weight += w
                sx += x * w
                sy += y * w
                offset += 4
            }
        }
        if (weight < target.red * .70f) return null // MapLibre symbol fade-in
        check(abs(sx.toFloat() / weight - target.expectedX) < 2 * density) {
            "${target.icon} moved sideways"
        }
        return (target.expectedY - sy.toFloat() / weight) / density
    }

    private fun checkMotion(icon: String, samples: List<Sample>) {
        check(samples.size >= 8) { "$icon produced only ${samples.size} frames while stationary" }
        val lo = samples.minOf { it.lift }
        val hi = samples.maxOf { it.lift }
        Log.i("CameraPins", "$icon ${samples.size} samples, $lo to $hi dp")
        if (icon == "goal") {
            check(lo > -1.5 && hi < 1.5 && hi - lo < 1) { "Destination moved: $lo to $hi dp" }
            return
        }
        check(lo in -1.6f..1.6f && hi in 2.4f..5.6f && hi - lo >= 2.3f) {
            "$icon tip failed to hover over its coordinate: $lo to $hi dp"
        }
        check(samples.map { it.lift.roundToInt() }.distinct().size >= 4) {
            "$icon jumped between endpoints"
        }
        for ((a, b) in samples.zipWithNext()) {
            check(abs(a.lift - b.lift) <= 1.45f + (b.time - a.time) * .010f) {
                "$icon snapped from $a to $b"
            }
        }
    }

    private fun scene(night: Boolean, gallery: Boolean, driving: Boolean = false) {
        val theme = if (driving) "driving" else if (night) "night" else "day"
        val camera = if (driving) RoadCamera(route[5], 17.0, 94.0, 50.0, false, false)
            else RoadCamera(RoadPoint(53.55312, 9.99455), 16.44 + log2(2.0 / density),
                0.0, 27.0, false, false)
        val empty = RoadFrame(camera, emptyList(), route, buildings3d = false, performanceMode = !driving)
        main {
            road.appearance(night)
            road.render(empty)
        }
        waitForMap(camera, theme, gallery)
        val pins = listOf(
            RoadPin("car", route.first(), "car", 10, 139.0),
            RoadPin("near", route[5], if (night) "activeMobile" else "active", 8, 0.0),
            RoadPin("fixed", route[13], "camera", 5, 0.0),
            RoadPin("temporary", route[15], "mobile", 5, 0.0),
            RoadPin("goal", route.last(), "goal", 7, 0.0)
        ).filter { !driving || it.id == "near" }
        val icons = RoadIcons(road.view.context)
        val manifest = JSONArray()
        val targets = pins.mapNotNull { pin ->
            val p = pin.point
            val at = main { map.projection.toScreenLocation(LatLng(p.lat, p.lon)) }
            val bitmap = icons.get(pin.icon)
            if (gallery) {
                save(bitmap, pin.icon)
                manifest.put(JSONObject().put("icon", pin.icon).put("x", at.x.toDouble())
                    .put("y", at.y.toDouble()).put("anchorY", pin.anchor.y.toDouble())
                    .put("rotation", pin.rotation).put("density", density.toDouble()))
            }
            if (pin.id == "car") null else target(pin, at, bitmap)
        }
        if (gallery) File(folder, "$theme.json").writeText(manifest.toString(2))

        // One render call. Do not feed GPS frames, move the map, or invalidate
        // the host during sampling. The camera animation must drive itself.
        main { road.render(empty.copy(pins = pins)) }
        val samples = targets.associateWith { mutableListOf<Sample>() }
        var captured = false
        val start = SystemClock.uptimeMillis()
        while (SystemClock.uptimeMillis() - start < 4200) {
            SystemClock.sleep(45)
            reader.acquireLatestImage()?.use { image ->
                val time = SystemClock.uptimeMillis() - start
                if (time < 800) return@use
                val values = targets.map { displacement(image, it) ?: return@use }
                targets.forEachIndexed { i, t -> samples.getValue(t).add(Sample(time, values[i])) }
                if (gallery && !captured) {
                    save(image, theme)
                    captured = true
                }
            }
        }
        samples.forEach { (t, values) -> checkMotion(t.icon, values) }
    }

    @Test fun warningTipsFloatAboveTheirCoordinatesWhileTheDestinationStaysFixed() {
        val args = InstrumentationRegistry.getArguments()
        val gallery = args.getString("cameraGallery") == "true"
        assumeTrue(gallery || args.getString("cameraPins") == "true")
        if (gallery) check(folder.isDirectory || folder.mkdirs())
        withMap {
            scene(night = false, gallery = gallery)
            scene(night = true, gallery = gallery)
            scene(night = true, gallery = gallery, driving = true)
        }
    }

    @Test fun viewportDeltasCannotReplaceCarGoalOrActiveWarnings() {
        val frames = RoadFrames()
        val driver = listOf(
            listOf("car", 53.55, 10.1, "car", 5, 97.0),
            listOf("active", 53.552, 10.12, "activeMobile", 2, 0.0),
            listOf("nearby", 53.558, 10.117, "camera", 1, 0.0),
            listOf("goal", 53.551, 10.14, "goal", 4, 0.0))
        val sites = listOf(
            listOf("a", 53.552, 10.12, "camera", 1, 0.0),
            listOf("b", 53.558, 10.117, "mobile", 3, 0.0),
            listOf("c", 53.53, 10.117, "camera", 1, 0.0))
        val initial = frames.decode(mapOf("pins" to driver))
        val merged = frames.decode(mapOf("cameraPins" to sites))
        check(merged.pins.size == 5)
        check(merged.pins.first { it.id == "car" }.rotation == 97.0)
        check(merged.pins.single { it.point.lat == 53.552 }.icon == "activeMobile")
        check(merged.pins.single { it.point.lat == 53.558 }.level == 3)
        check(frames.decode(mapOf("pins" to driver)).pins == merged.pins)
        val off = frames.decode(mapOf("cameraPins" to emptyList<Any>()))
        check(off.pins == initial.pins)
        val overview = frames.decode(mapOf("cameraDots" to "{}"))
        check(overview.pins.map { it.id }.toSet() == setOf("goal", "car", "active"))
        check(frames.decode(mapOf("pins" to emptyList<Any>())).pins.isEmpty())
    }

    @Test fun roadShowsDenseAndDetailedCameraLayersBelowTextInBothStyles() {
        val args = InstrumentationRegistry.getArguments()
        assumeTrue(args.getString("cameraGallery") == "true" || args.getString("cameraPins") == "true")
        viewport = true
        val coordinates = (0 until 300).joinToString(",") {
            "[${9.993 + (it % 20) * .00015},${53.5525 + it / 20 * .00009}]"
        }
        val dots = """{"type":"FeatureCollection","features":[
            {"type":"Feature","properties":{"mobile":false},
             "geometry":{"type":"MultiPoint","coordinates":[$coordinates]}},
            {"type":"Feature","properties":{"mobile":true},
             "geometry":{"type":"MultiPoint","coordinates":[[9.994,53.5522]]}}]}"""
        val camera = RoadCamera(RoadPoint(53.55312, 9.99455), 16.44, 0.0, 0.0, false, false)
        val frames = RoadFrames()
        val overview = frames.decode(mapOf("buildings3d" to false, "cameraDots" to dots))
            .copy(camera = camera)
        check(frames.decode(emptyMap<String, Any>()).cameraDots == dots)
        val detail = frames.decode(mapOf("cameraDots" to null, "cameraPins" to listOf(
            listOf("fixed", 53.55312, 9.99455, "camera", 1, 0.0),
            listOf("mobile", 53.5524, 9.9953, "mobile", 1, 0.0))))
        check(detail.cameraDots == null)
        withMap {
            val rect = RectF(0f, 0f, reader.width.toFloat(), reader.height.toFloat())
            fun rendered(dense: Boolean) {
                repeat(320) {
                    check(!failed.get())
                    reader.acquireLatestImage()?.close()
                    val ready = main {
                        if (!::map.isInitialized) return@main false
                        val style = map.style ?: return@main false
                        if (!style.isFullyLoaded) return@main false
                        val order = style.layers.map { it.id }
                        for (id in listOf("fixed-dots", "mobile-dots", "camera-pins")) {
                            for (line in listOf("pavement-route", "pavement-next", "pavement-rise",
                                "route", "next", "rise")) {
                                check(order.indexOf(line) in 0 until order.indexOf(id))
                            }
                            check(order.indexOf(id) in 0 until order.indexOf("road-names"))
                            check(order.indexOf(id) < order.indexOf("towns"))
                        }
                        fun visible(id: String) = map.queryRenderedFeatures(rect, id).isNotEmpty()
                        visible("road-names") && visible("fixed-dots") == dense &&
                            visible("mobile-dots") == dense && visible("camera-pins") != dense
                    }
                    if (ready) return
                    SystemClock.sleep(90)
                }
                error("Road layers not rendered, dense=$dense")
            }
            main { road.render(overview) }
            rendered(true)
            main { road.render(detail) }
            rendered(false)
            main { road.appearance(true) }
            rendered(false)
            main { road.render(overview) }
            rendered(true)
        }
    }

    private fun withMap(block: () -> Unit) {
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        reader = ImageReader.newInstance(1440, 900, PixelFormat.RGBA_8888, 3)
        reader.use {
            val display = checkNotNull(manager.createVirtualDisplay(
                "PrioCar camera pins", reader.width, reader.height, 320, reader.surface, flags))
            var window: Presentation? = null
            try {
                main {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    road = NativeRoad(presentation.context, events)
                    val host = road.view as ViewGroup
                    (0 until host.childCount).map(host::getChildAt).filterIsInstance<MapView>()
                        .single().getMapAsync { map = it }
                    presentation.setContentView(host)
                    presentation.show()
                    road.start()
                    road.resume()
                }
                block()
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
    }
}
