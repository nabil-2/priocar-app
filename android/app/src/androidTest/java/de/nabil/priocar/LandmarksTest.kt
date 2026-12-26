package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.style.sources.VectorSource
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.*

/** Opt in with -e landmarks true. Uses only tiles loaded by the normal map. */
@RunWith(AndroidJUnit4::class)
class LandmarksTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val failed = AtomicBoolean()
    private val events = object : RoadEvents {
        override fun gesture() = Unit
        override fun choose(lat: Double, lon: Double) = Unit
        override fun failure() { failed.set(true) }
        override fun loaded() = Unit
    }

    private fun waitFor(reader: ImageReader, label: String, ready: () -> Boolean) {
        val until = SystemClock.elapsedRealtime() + 30000
        while (SystemClock.elapsedRealtime() < until) {
            reader.acquireLatestImage()?.close()
            check(!failed.get()) { "MapLibre failed at $label" }
            var ok = false
            instrumentation.runOnMainSync { ok = ready() }
            if (ok) return
            SystemClock.sleep(120)
        }
        error("Timed out waiting for $label")
    }

    private fun capture(reader: ImageReader, road: NativeRoad, id: String) {
        val until = SystemClock.elapsedRealtime() + 1250
        var pixels: ByteBuffer? = null
        while (SystemClock.elapsedRealtime() < until) {
            instrumentation.runOnMainSync { road.view.invalidate() }
            SystemClock.sleep(110)
            reader.acquireLatestImage()?.use { frame ->
                val plane = frame.planes.first()
                if (plane.pixelStride != 4) return@use
                val data = plane.buffer
                val packed = pixels ?: ByteBuffer.allocateDirect(reader.width * reader.height * 4)
                val base = data.position()
                packed.clear()
                repeat(reader.height) { y ->
                    val start = base + y * plane.rowStride
                    data.limit(start + reader.width * 4)
                    data.position(start)
                    packed.put(data)
                }
                packed.flip()
                pixels = packed
            }
        }
        val image = Bitmap.createBitmap(reader.width, reader.height, Bitmap.Config.ARGB_8888)
        image.copyPixelsFromBuffer(checkNotNull(pixels))
        File(app.cacheDir, "city-$id.png").outputStream().use {
            image.compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        image.recycle()
    }

    @Test fun landmarksSurviveStyleChangesAndRespectBuildingsSetting() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("landmarks") == "true")
        val movie = InstrumentationRegistry.getArguments().getString("cityFilm") == "true"
        val sheet = InstrumentationRegistry.getArguments().getString("citySheet") == "true"
        val webGallery = InstrumentationRegistry.getArguments().getString("cityGallery") == "true"
        check(!sheet || !movie)
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        ImageReader.newInstance(if (sheet) 640 else 1440, if (sheet) 320 else 900,
            PixelFormat.RGBA_8888, 3).use { reader ->
            val display = checkNotNull(manager.createVirtualDisplay(
                "PrioCar skyline", reader.width, reader.height, if (sheet) 160 else 230, reader.surface, flags))
            var window: Presentation? = null
            var renderer: NativeRoad? = null
            var map: MapLibreMap? = null
            val idle = AtomicBoolean()
            try {
                instrumentation.runOnMainSync {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    val road = NativeRoad(presentation.context, events, false)
                    renderer = road
                    road.avatar.frameTimeMillis = 0L
                    val host = road.view as ViewGroup
                    (0 until host.childCount).map(host::getChildAt).filterIsInstance<MapView>()
                        .single().also { mapView ->
                            if (webGallery || sheet) mapView.addOnDidBecomeIdleListener { idle.set(true) }
                        }.getMapAsync { map = it }
                    presentation.setContentView(road.view)
                    presentation.show()
                    road.start()
                    road.resume()
                }
                val road = checkNotNull(renderer)
                fun view(label: String, lat: Double, lon: Double, zoom: Double, bearing: Double,
                         night: Boolean = false, enabled: Boolean = true, tilt: Double = 60.0,
                         weather: RoadWeather? = null) {
                    val camera = RoadCamera(RoadPoint(lat, lon), zoom, bearing, tilt, false, false)
                    val tileDeadline = SystemClock.elapsedRealtime() + 4500
                    instrumentation.runOnMainSync {
                        idle.set(false)
                        road.appearance(night)
                        road.render(RoadFrame(camera, emptyList(), emptyList(),
                            buildings3d = enabled, weather = weather))
                    }
                    waitFor(reader, label) {
                        val style = map?.style ?: return@waitFor false
                        if (!style.isFullyLoaded) return@waitFor false
                        // A loaded style may still show low-detail parent tiles
                        // or labels from the previous camera. Allow MapLibre
                        // to finish layout without hanging on a slow source.
                        if ((webGallery || sheet) && !idle.get() && SystemClock.elapsedRealtime() < tileDeadline) {
                            return@waitFor false
                        }
                        val layer = style.getLayer(CityLandmarks.ID) ?: return@waitFor false
                        check((layer.visibility.value == "visible") == enabled)
                        // Switching to footprints must also unreserve the
                        // surrounding space for normal street typography.
                        val clearance = style.getLayer(StreetLabelOcclusion.ID)
                        check((clearance?.visibility?.value == "visible") == enabled)
                        val source = style.getSourceAs<VectorSource>("streets") ?: return@waitFor false
                        source.querySourceFeatures(arrayOf("building"), null).isNotEmpty()
                    }
                    capture(reader, road, label)
                    instrumentation.runOnMainSync {
                        val m = checkNotNull(map)
                        if (label.startsWith("light-")) {
                            val light = checkNotNull(m.style?.light)
                            val sample = BuildingLight.sample(weather.takeIf { enabled },
                                System.currentTimeMillis(), night)
                            check(light.anchor == if (sample == null) "viewport" else "map")
                            check(abs(light.intensity - (sample?.intensity ?: .52f)) < .001f)
                        }
                        if (enabled && label == "harbour") {
                            val viewport = android.graphics.RectF(0f, 0f, 1440f, 900f)
                            val visible = m.queryRenderedFeatures(viewport, "buildings")
                            check(visible.none { CityLandmarks.replaces(it.id()) })
                        }
                    }
                }
                if (InstrumentationRegistry.getArguments().getString("cityDaylight") == "true") {
                    // Simulated conditions at one fixed camera. Keep the existing map
                    // assets, labels and display mode controls for visual comparisons.
                    fun captureLight(id: String, data: RoadWeather?, dark: Boolean = false,
                                     enabled: Boolean = true, bearing: Double = 303.0) {
                        val time = System.currentTimeMillis()
                        val scene = data?.copy(utcMillis = when (id) {
                            "stale" -> time - 91000
                            "expiry" -> time - 89400
                            else -> time
                        })
                        view("light-$id", 53.5485, 10.00145, 18.22, bearing, dark, enabled, 54.0, scene)
                    }
                    val t = System.currentTimeMillis()
                    val day = RoadWeather(t, 145.0, 45.0, true, RoadWeather.DRY, 0.0, 0.0,
                        null, null, null, t+600000, t+600000, t+3600000, false, true)
                    val dusk = day.copy(azimuthDeg = 250.0, elevationDeg = 4.0, rising = false)
                    val cloudy = day.copy(cloudFraction = 1.0)
                    captureLight("base", null)
                    captureLight("dawn", day.copy(azimuthDeg = 100.0, elevationDeg = 4.0))
                    captureLight("day", day)
                    captureLight("turn", day, bearing = 33.0)
                    captureLight("cloudy", cloudy)
                    captureLight("rain", cloudy.copy(kind = RoadWeather.RAIN, mmPerHour = 8.0))
                    captureLight("snow", cloudy.copy(kind = RoadWeather.SNOW, mmPerHour = 8.0))
                    captureLight("dusk", dusk)
                    captureLight("stale", dusk)
                    captureLight("expiry", dusk)
                    captureLight("flat", day, enabled = false)
                    captureLight("night", dusk.copy(elevationDeg = -24.0), dark = true)
                    captureLight("override", day, dark = true)
                    captureLight("reset", null, dark = true)
                    return
                }
                if (sheet) {
                    val poses = org.json.JSONArray(File(app.cacheDir, "tour-poses.json").readText())
                    val places = app.assets.open("flutter_assets/assets/hamburg.json")
                        .bufferedReader().use { org.json.JSONArray(it.readText()) }
                    check(poses.length() == places.length())
                    // Optional contact sheets for choosing clear initial views.
                    // Keep the same centre-height ray while changing the bearing.
                    val angles = InstrumentationRegistry.getArguments().getString("cityAngles")
                    if (angles != null) {
                        for (id in angles.split(',').map(String::toInt)) {
                            val place = places.getJSONObject(id - 1)
                            val pose = poses.getJSONArray(id - 1)
                            val lat = place.getDouble("lat")
                            val lon = place.getDouble("lon")
                            val tilt = pose.getDouble(4)
                            val shift = .49 * place.getDouble("height") * tan(Math.toRadians(tilt)) / 111319.49
                            for (i in 1..5) {
                                val angle = (place.getDouble("bearing") + i * 60) % 360
                                view("angles-$id-$i", lat + shift * cos(Math.toRadians(angle)),
                                    lon + shift * sin(Math.toRadians(angle)) / cos(Math.toRadians(lat)),
                                    pose.getDouble(2), angle, tilt = tilt)
                            }
                        }
                        return
                    }
                    val subset = InstrumentationRegistry.getArguments().getString("cityIndices")
                        ?.split(',')?.map { it.toInt() - 1 }
                    for (i in subset ?: (0 until poses.length()).toList()) {
                        val p = poses.getJSONArray(i)
                        check(p.getDouble(3) == places.getJSONObject(i).getDouble("bearing"))
                        view("sheet-" + (i + 1).toString().padStart(2, '0'),
                            p.getDouble(0), p.getDouble(1), p.getDouble(2), p.getDouble(3),
                            tilt = p.getDouble(4))
                    }
                    return
                }
                if (movie) {
                    // Simulated orbit sampled at 60 fps. Wait for the map to
                    // finish each pose independently of device throughput.
                    val dir = File(app.cacheDir, "city-film")
                    check(dir.isDirectory || dir.mkdirs())
                    var frame = 0
                    fun shoot(lat: Double, lon: Double, height: Double, zoom: Double,
                              from: Double, until: Double, night: Boolean) {
                        val tilt = 55.0
                        val shift = .49 * height * tan(Math.toRadians(tilt)) / 111319.49
                        fun pose(i: Int): RoadCamera {
                            val angle = from + (until - from) * i / 179
                            val target = RoadPoint(lat + shift * cos(Math.toRadians(angle)),
                                lon + shift * sin(Math.toRadians(angle)) / cos(Math.toRadians(lat)))
                            return RoadCamera(target, zoom, angle, tilt, false, false)
                        }
                        val start = pose(0)
                        view("start-$frame", start.target.lat, start.target.lon, zoom, from, night, tilt = tilt)
                        repeat(180) { i ->
                            instrumentation.runOnMainSync {
                                road.render(RoadFrame(pose(i), emptyList(), emptyList()))
                            }
                            // The first queued readback can belong to the previous
                            // camera when the render thread trails the main looper.
                            fun snapshot(): Bitmap {
                                val gate = CountDownLatch(1)
                                var capture: Bitmap? = null
                                instrumentation.runOnMainSync {
                                    checkNotNull(map).snapshot { image ->
                                        capture = image
                                        gate.countDown()
                                    }
                                }
                                val deadline = SystemClock.uptimeMillis() + 5000
                                while (!gate.await(20, TimeUnit.MILLISECONDS)) {
                                    reader.acquireLatestImage()?.close()
                                    check(!failed.get() && SystemClock.uptimeMillis() < deadline)
                                }
                                reader.acquireLatestImage()?.close()
                                return checkNotNull(capture)
                            }
                            snapshot().recycle()
                            val pixels = snapshot()
                            val file = File(dir, (frame++).toString().padStart(3, '0') + ".jpg")
                            file.outputStream().buffered().use {
                                check(pixels.compress(Bitmap.CompressFormat.JPEG, 97, it))
                            }
                            pixels.recycle()
                        }
                    }
                    shoot(53.541238, 9.9841032, 110.0, 17.91, 13.0, 49.0, false)
                    shoot(53.5504116, 9.9923721, 112.0, 17.96, 188.0, 220.0, false)
                    shoot(53.541238, 9.9841032, 110.0, 17.91, 49.0, 13.0, true)
                    return
                }
                if (webGallery) {
                    fun gallery(id: String, lat: Double, lon: Double, zoom: Double, angle: Double, pitch: Double) {
                        view(id, lat, lon, zoom, angle, tilt = pitch)
                        view("$id-off", lat, lon, zoom, angle, enabled = false, tilt = pitch)
                        view("$id-night", lat, lon, zoom, angle, night = true, tilt = pitch)
                    }
                    // Capture chosen tour stops at full resolution in the
                    // same three states as the headline landmarks.
                    val ids = InstrumentationRegistry.getArguments().getString("cityIndices")
                    if (ids != null) {
                        val places = app.assets.open("flutter_assets/assets/hamburg.json")
                            .bufferedReader().use { org.json.JSONArray(it.readText()) }
                        for (id in ids.split(',').map(String::toInt)) {
                            val p = places.getJSONObject(id - 1)
                            val angle = p.getDouble("bearing")
                            val height = p.getDouble("height")
                            val width = p.getDouble("width")
                            val tilt = 55.0
                            val pitch = Math.toRadians(tilt)
                            val lat = p.getDouble("lat")
                            val scale = cos(Math.toRadians(lat))
                            val shift = .49 * height * tan(pitch) / 111319.49
                            val span = maxOf(width / 710, (height * sin(pitch) + .58 * width * cos(pitch)) / 363)
                            val zoom = kotlin.math.log2(156543.03393 * scale /
                                (span + .49 * height / (cos(pitch) * 939))).coerceIn(15.6, 22.5)
                            gallery("place-$id", lat + shift * cos(Math.toRadians(angle)),
                                p.getDouble("lon") + shift * sin(Math.toRadians(angle)) / scale, zoom, angle, tilt)
                        }
                        return
                    }
                    gallery("kontor", 53.5485, 10.00145, 18.22, 303.0, 54.0)
                    gallery("harbour", 53.54186, 9.98472, 18.0, 29.0, 56.0)
                    gallery("hall", 53.5498, 9.99198, 18.1, 202.0, 54.0)
                    gallery("michel", 53.54871, 9.9801, 18.0, 65.0, 54.0)
                    gallery("spire", 53.5649, 9.9758, 16.91, 0.0, 52.0)
                    gallery("hbf", 53.55311, 10.00735, 17.48, 42.0, 55.0)
                    gallery("stadium", 53.5873, 9.8991, 17.14, 38.0, 45.0)
                    view("concert", 53.54166, 9.98497, 18.1, 52.0, tilt = 48.0)
                    return
                }
                view("harbour", 53.54186, 9.98472, 18.0, 29.0, tilt = 56.0)
                view("flat", 53.54186, 9.98472, 18.0, 29.0, enabled = false, tilt = 56.0)
                view("hall", 53.5498, 9.99198, 18.1, 202.0, tilt = 54.0)
                view("michel", 53.54871, 9.9801, 18.0, 65.0, tilt = 54.0)
                view("spire", 53.5647, 9.9758, 17.12, 0.0, tilt = 52.0)
                view("dusk", 53.54186, 9.98472, 18.0, 29.0, night = true, tilt = 56.0)
                view("market", 53.5498, 9.99198, 18.1, 202.0, night = true, tilt = 54.0)
                view("kontor", 53.5485, 10.00145, 18.22, 303.0, night = true, tilt = 54.0)
                view("hbf", 53.55311, 10.00735, 17.48, 42.0, tilt = 55.0)
                view("concert", 53.54166, 9.98497, 18.1, 52.0, tilt = 48.0)
                view("terrace", 53.53991, 9.99333, 18.9, 28.0, tilt = 59.0)
                view("warehouse", 53.54483, 9.9973, 19.35, 225.0, tilt = 52.0)
                view("station", 53.5611, 9.9899, 18.0, 28.0, tilt = 50.0)
                view("hotel", 53.55688, 10.0052, 18.3, 120.0, tilt = 47.0)
                view("stadium", 53.5873, 9.8991, 17.14, 38.0, tilt = 45.0)
                view("millerntor", 53.55462, 9.9682, 17.4, 70.0, tilt = 46.0)
                view("lokstedt", 53.59301, 9.96872, 19.16, 24.0, tilt = 51.0)
                view("rothenburg", 53.53231, 10.0421, 18.9, 24.0, tilt = 51.0)
                view("lod", 53.5486, 9.9898, 15.9, 17.0, tilt = 54.0)
            } finally {
                try {
                    instrumentation.runOnMainSync {
                        renderer?.pause()
                        renderer?.stop()
                        renderer?.destroy()
                        window?.dismiss()
                    }
                } finally {
                    display.release()
                }
            }
        }
    }
}
