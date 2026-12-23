package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.util.Log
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
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.style.sources.VectorSource
import org.maplibre.geojson.*
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.*

/** Opt in with -e facadeMap true. Uses only tiles loaded by the normal map. */
@RunWith(AndroidJUnit4::class)
class FacadeMapTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val centre = RoadPoint(53.547365, 9.988268)
    private val failed = AtomicBoolean()
    private val events = object : RoadEvents {
        override fun gesture() = Unit
        override fun choose(lat: Double, lon: Double) = Unit
        override fun failure() { failed.set(true) }
        override fun loaded() = Unit
    }

    private fun scene(car: RoadPin, focus: Boolean, lights: Int) = RoadFrame(
        RoadCamera(car.point, 18.5, car.rotation - 20, 45.0, ahead = false, animate = false),
        listOf(car), emptyList(), avatar = "golf6r", focus = focus, vehicleLights = lights
    )

    // Choose a real, nearby straight facade. Test both sides of each edge
    // independently of production winding and reject origins inside any footprint.
    private fun position(features: List<Feature>): RoadPin? {
        val east = 111320 * cos(Math.toRadians(centre.lat))
        fun Point.x() = (longitude() - centre.lon) * east
        fun Point.y() = (latitude() - centre.lat) * 111320
        val rings = features.filterNot {
            it.hasProperty("hide_3d") || (it.getNumberProperty("render_min_height")?.toDouble() ?: 0.0) > 1
        }.flatMap { f ->
            when (val g = f.geometry()) {
                is Polygon -> listOfNotNull(g.coordinates().firstOrNull())
                is MultiPolygon -> g.coordinates().mapNotNull { it.firstOrNull() }
                else -> emptyList()
            }
        }.filter { ring -> ring.any { abs(it.x()) < 140 && abs(it.y()) < 140 } }
        fun inside(x: Double, y: Double) = rings.any { ring ->
            var hit = false
            for (i in 1 until ring.size) {
                val a = ring[i - 1]
                val b = ring[i]
                if ((a.y() > y) != (b.y() > y) &&
                    x < a.x() + (b.x() - a.x()) * (y - a.y()) / (b.y() - a.y())) hit = !hit
            }
            hit
        }
        var best: RoadPin? = null
        var nearest = 105.0
        for (ring in rings) for (i in 1 until ring.size) {
            val a = ring[i - 1]
            val b = ring[i]
            val dx = b.x() - a.x()
            val dy = b.y() - a.y()
            val length = hypot(dx, dy)
            if (length < 9.0) continue
            for (side in listOf(1.0, -1.0)) {
                val nx = -dy / length * side
                val ny = dx / length * side
                val x = (a.x() + b.x()) / 2 - nx * 4.5
                val y = (a.y() + b.y()) / 2 - ny * 4.5
                if (hypot(x, y) >= nearest || inside(x, y) ||
                    (-3..4).any { inside(x + it * nx, y + it * ny) } ||
                    !inside(x + 5 * nx, y + 5 * ny)) continue
                nearest = hypot(x, y)
                best = RoadPin("car", RoadPoint(centre.lat + y / 111320, centre.lon + x / east),
                    "car", 5, (Math.toDegrees(atan2(nx, ny)) + 360) % 360)
            }
        }
        return best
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
        val until = SystemClock.elapsedRealtime() + 1200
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
        image.copyPixelsFromBuffer(pixels ?: return)
        File(app.cacheDir, "facade-$id.png").outputStream().use {
            image.compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        image.recycle()
    }

    @Test fun illuminatesLoadedFacadeAndClearsItWhenLightsGoOff() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("facadeMap") == "true")
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        ImageReader.newInstance(960, 1024, PixelFormat.RGBA_8888, 3).use { reader ->
            val display = checkNotNull(manager.createVirtualDisplay(
                "PrioCar facade", reader.width, reader.height, 260, reader.surface, flags))
            var window: Presentation? = null
            var renderer: NativeRoad? = null
            var map: MapLibreMap? = null
            try {
                instrumentation.runOnMainSync {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    val road = NativeRoad(presentation.context, events, true)
                    renderer = road
                    road.avatar.frameTimeMillis = 0L
                    val host = road.view as ViewGroup
                    (0 until host.childCount).map(host::getChildAt).filterIsInstance<MapView>()
                        .single().getMapAsync { map = it }
                    presentation.setContentView(road.view)
                    presentation.show()
                    road.start()
                    road.resume()
                    road.render(scene(RoadPin("car", centre, "car", 5, 85.0), false, 16))
                }
                val road = checkNotNull(renderer)
                var target: RoadPin? = null
                waitFor(reader, "Hamburg building tiles") {
                    val style = map?.style ?: return@waitFor false
                    if (!style.isFullyLoaded || !road.avatar.hasPixels) return@waitFor false
                    val source = style.getSourceAs<VectorSource>("streets") ?: return@waitFor false
                    target = position(source.querySourceFeatures(arrayOf("building"), null))
                    target != null
                }
                val car = checkNotNull(target)
                Log.i("FacadeMapTest", "Testing real wall from $car")
                val sourceId = "headlight-wash"
                waitFor(reader, "night beams in regular navigation") {
                    road.render(scene(car, false, 0))
                    val source = map?.style?.getSourceAs<GeoJsonSource>(sourceId) ?: return@waitFor false
                    source.querySourceFeatures(null).any { it.hasProperty("tint") }
                }
                instrumentation.runOnMainSync {
                    road.render(scene(car, false, 16))
                    road.render(scene(car, true, 16))
                    road.avatar.frameTimeMillis = 1750L
                    road.render(scene(car, true, 16))
                }
                for ((raised, lights) in listOf(true to true, false to true, true to true, true to false)) {
                    waitFor(reader, "headlight-wash buildings=$raised lights=$lights") {
                        road.render(scene(car, true, if (lights) 24 else 16).copy(buildings3d = raised))
                        val style = map?.style ?: return@waitFor false
                        val source = style.getSourceAs<GeoJsonSource>(sourceId) ?: return@waitFor false
                        if (style.getLayer(sourceId) !is FillExtrusionLayer) return@waitFor false
                        val layer = style.getLayerAs<FillExtrusionLayer>("buildings") ?: return@waitFor false
                        if (!layer.fillExtrusionHeight.isExpression || !layer.fillExtrusionBase.isExpression) {
                            return@waitFor false
                        }
                        if ((layer.visibility.value == "visible") != raised ||
                            (style.getLayer("footprints")?.visibility?.value == "visible") == raised ||
                            (style.getLayer(sourceId)?.visibility?.value == "visible") != raised) return@waitFor false
                        val features = source.querySourceFeatures(null)
                        if (lights && raised) features.any { it.hasProperty("tint") && it.hasProperty("top") }
                        else features.isEmpty()
                    }
                    capture(reader, road, if (!raised) "flat" else if (lights) "on" else "off")
                }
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
