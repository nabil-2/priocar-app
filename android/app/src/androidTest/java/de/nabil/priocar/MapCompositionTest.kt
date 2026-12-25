package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.view.TextureView
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.sources.GeoJsonSource
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.*

/** Opt in with -e composite true. Capture actual GPU output, including
 * occlusion by a known wall on the water, independent of changes in OSM. */
@RunWith(AndroidJUnit4::class)
class MapCompositionTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val failed = AtomicBoolean()
    private val frames = AtomicInteger()
    private lateinit var reader: ImageReader
    private lateinit var road: NativeRoad
    private lateinit var surface: MapView
    private lateinit var map: MapLibreMap
    private val events = object : RoadEvents {
        override fun gesture() = Unit
        override fun choose(lat: Double, lon: Double) = Unit
        override fun failure() { failed.set(true) }
        override fun loaded() = Unit
    }

    private fun main(block: () -> Unit) = instrumentation.runOnMainSync(block)

    private fun await(label: String, timeout: Long = 35000L, ready: () -> Boolean) {
        val until = SystemClock.elapsedRealtime() + timeout
        while (SystemClock.elapsedRealtime() < until) {
            reader.acquireLatestImage()?.close()
            check(!failed.get()) { "Map failed at $label" }
            var ok = false
            main { ok = ready() }
            if (ok) return
            SystemClock.sleep(85)
        }
        error("Timed out at $label after ${frames.get()} frames")
    }

    private fun capture(label: String, settle: Long = 850L): Bitmap {
        val minTime = SystemClock.elapsedRealtime() + settle
        val before = frames.get()
        await(label) {
            map.triggerRepaint()
            frames.get() >= before + 3 && SystemClock.elapsedRealtime() >= minTime
        }
        SystemClock.sleep(140)
        var shot: Bitmap? = null
        main { shot = (surface.renderView as TextureView).bitmap }
        val bitmap = checkNotNull(shot)
        File(app.cacheDir, "map-$label.png").outputStream().use {
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        return bitmap
    }

    private fun frame(label: String, input: RoadFrame, night: Boolean = false, settle: Long = 850L): Bitmap {
        main {
            road.appearance(night)
            road.render(input)
        }
        await(label) {
            val style = map.style
            style?.isFullyLoaded == true && style.getLayer("earth") != null &&
                (input.avatar == "arrow" || road.avatar.hasPixels)
        }
        return capture(label, settle)
    }

    private fun position(label: String, image: Bitmap, point: RoadPoint): Int {
        var x = 0
        var y = 0
        main {
            val pixel = map.projection.toScreenLocation(LatLng(point.lat, point.lon))
            x = pixel.x.roundToInt()
            y = pixel.y.roundToInt()
        }
        var count = 0
        var sum = 0L
        for (i in max(0, x-70)..min(image.width-1, x+70)) {
            for (j in max(0, y-65)..min(image.height-1, y+65)) {
                val rgb = image.getPixel(i,j)
                if (Color.red(rgb) > 95 && Color.red(rgb) > Color.green(rgb) * 1.65 &&
                    Color.red(rgb) > Color.blue(rgb) * 1.45) {
                    count++
                    sum += i
                }
            }
        }
        if (count > 30) {
            val centre = sum.toDouble() / count
            assertEquals("Vehicle alignment in $label", x.toDouble(), centre, 8.0)
        }
        return count
    }

    private fun verifyVehicle() {
        val p = RoadPoint(53.56630, 10.0084) // Außenalster
        val driver = RoadPin("car", p, "car", 5, 0.0)
        fun input(dx: Double) = RoadFrame(
            RoadCamera(p.copy(lon = p.lon + dx), 19.35, 0.0, 55.0, false, false),
            listOf(driver), emptyList(), avatar = "golf6r", vehiclePaint = 0xfc1814)
        for ((i, dx) in listOf(0.0, .00019, -.00019).withIndex()) {
            val name = "driver-$i"
            val shot = frame(name, input(dx))
            val visible = position(name, shot, p)
            shot.recycle()
            assertTrue("No projected red vehicle in $name ($visible pixels)", visible > 35)
        }
        // A newly rendered stationary pose can first arrive outside
        // the viewport. Returning without any new fix must still work.
        frame("far-away", input(.01)).recycle()
        val back = frame("return", input(0.0))
        assertTrue("No vehicle on returning to the same point", position("return", back, p) > 35)
        back.recycle()

        // Follow in the driving view with top padding and a nonzero bearing.
        // On every interpolated frame the point under the car stays fixed
        // in screen space, independent of how fast the GPU is drawing.
        fun driving(at: RoadPoint, animate: Boolean) = input(0.0).copy(
            camera = RoadCamera(at, 19.35, 40.0, 55.0, true, animate),
            pins = listOf(driver.copy(point = at, rotation = 40.0)))
        val lead = frame("follow", driving(p, false))
        assertTrue("No vehicle in the padded driving view", position("follow",lead,p) > 35)
        lead.recycle()
        val moved = p.copy(lon = p.lon + .00038)
        main { road.render(driving(moved, true)) }
        for (i in 0..3) {
            SystemClock.sleep(42)
            reader.acquireLatestImage()?.close()
            var sample: Bitmap? = null
            var point = p
            main {
                val centre = checkNotNull(map.cameraPosition.target)
                point = RoadPoint(centre.latitude, centre.longitude)
                sample = (surface.renderView as TextureView).bitmap
            }
            val image = checkNotNull(sample)
            assertTrue("Vehicle slipped away during follow step $i", position("step-$i", image, point) > 35)
            image.recycle()
        }
        val path = listOf(p.copy(lon = p.lon - .0006), p.copy(lon = p.lon + .0006))
        val at = input(0.0).copy(route = path)
        frame("approach", at).recycle()
        main {
            val style = checkNotNull(map.style)
            val points = listOf(-.00025 to -.00017, .00025 to -.00017,
                .00025 to -.00011, -.00025 to -.00011, -.00025 to -.00017)
                .joinToString(",") { (x,y) -> "[${p.lon+x},${p.lat+y}]" }
            val wall = """{"type":"Feature","properties":{},"geometry":{"type":"Polygon","coordinates":[[$points]]}}"""
            style.addSource(GeoJsonSource("occluder", wall))
            style.addLayerAbove(FillExtrusionLayer("occluder", "occluder").withProperties(
                fillExtrusionBase(0f), fillExtrusionHeight(50f), fillExtrusionOpacity(1f),
                fillExtrusionColor(Color.rgb(178,181,183))), "buildings")
        }
        val behind = capture("occluded", 1400)
        assertTrue("A vehicle must not paint through a facade", position("occluded", behind, p) < 12)
        // The middle of the road lies fully behind the wall, so this row
        // should contain blue runs interrupted by sections of the facade.
        val y = behind.height/2
        var changes = 0
        var blue = false
        for (x in behind.width/2-100..behind.width/2+100) {
            val pixel = behind.getPixel(x,y)
            val isBlue = Color.blue(pixel) > 170 && Color.blue(pixel) > 1.45 * Color.red(pixel)
            if (blue != isBlue) changes++
            blue = isBlue
        }
        behind.recycle()
        assertTrue("Covered route should be dashed ($changes changes)", changes >= 4)
        main {
            val style = checkNotNull(map.style)
            style.removeLayer("occluder")
            style.removeSource("occluder")
        }
        frame("night-car", input(0.0), night = true, settle = 1800).recycle()
    }

    private fun verifyEarth() {
        for (night in listOf(false, true)) {
            val world = frame(if (night) "night-earth" else "day-earth", RoadFrame(
                RoadCamera(RoadPoint(25.0, 10.0), 1.0, 0.0, 0.0, false, false), emptyList(), emptyList()),
                night, 2400)
            val radius = min(world.width,world.height) * .43
            val rim = (world.width*.5 + radius).roundToInt()
            val equator = world.height/2
            val corner = world.getPixel(10, 10)
            assertTrue("Space around globe", Color.red(corner) < 70 && Color.green(corner) < 70)
            val edge = (rim-7..rim+7).maxOf { x -> Color.blue(world.getPixel(x,equator)) }
            assertTrue("Missing spherical atmosphere ($edge)", edge > 70)
            val colours = mutableSetOf<Int>()
            for (x in 0 until world.width step 5) for (y in 0 until world.height step 5) {
                if (hypot(x-world.width*.5,y-world.height*.5) < radius*.85) colours.add(world.getPixel(x,y))
            }
            assertTrue("Earth requires textured land and water", colours.size > 200)
            world.recycle()
        }
    }

    private fun verifyLongRoute() {
        val west = RoadPoint(0.0,-54.0)
        val east = RoadPoint(0.0,54.0)
        val input = RoadFrame(RoadCamera(RoadPoint(0.0, 0.0),2.0,0.0,0.0,false,false),
            listOf(RoadPin("goal",east,"goal",4,0.0)), listOf(west, east))
        val image = frame("world-route", input, night = true, settle = 1600)
        val y = image.height/2
        val blue = (image.width/2-110..image.width/2+110).count { x ->
            val pixel = image.getPixel(x,y)
            Color.blue(pixel) > 162 && Color.blue(pixel) > 1.45 * Color.red(pixel)
        }
        image.recycle()
        assertTrue("The globe obscured a long route ($blue route pixels)", blue > 175)
        main {
            assertEquals("none", map.style?.getLayer("earth")?.visibility?.value)
            assertEquals("visible", map.style?.getLayer("pins")?.visibility?.value)
        }
    }

    private fun inspectCity() {
        fun city(label: String, lat: Double, lon: Double, zoom: Double, angle: Double,
                 tilt: Double, night: Boolean, terrain: Boolean = false) {
            val input = RoadFrame(RoadCamera(RoadPoint(lat,lon),zoom,angle,tilt,false,false),
                emptyList(), emptyList(), terrain = terrain)
            frame(label,input,night,2200).recycle()
        }
        for (zoom in listOf(4.5, 8.0, 12.0, 15.9, 17.7)) {
            city("lights-$zoom", 53.5498,9.99198,zoom,17.0,if (zoom >= 12) 48.0 else 0.0,true)
        }
        for (angle in listOf(0.0, 72.0, 154.0)) {
            city("speersort-$angle",53.55065,10.0,17.9,angle,53.0,false,true)
        }
    }

    @Test fun projectedVehicleCoveredRouteTerrainAndGlobe() {
        val args = InstrumentationRegistry.getArguments()
        assumeTrue(args.getString("composite") == "true")
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        reader = ImageReader.newInstance(960, 600, PixelFormat.RGBA_8888, 3)
        val display = checkNotNull(manager.createVirtualDisplay("PrioCar visual checks", 960, 600, 240, reader.surface, flags))
        var window: Presentation? = null
        try {
            main {
                val presentation = Presentation(app, display.display)
                window = presentation
                presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                road = NativeRoad(presentation.context, events, false)
                val group = road.view as ViewGroup
                surface = (0 until group.childCount).map(group::getChildAt).filterIsInstance<MapView>().single()
                surface.addOnDidFinishRenderingFrameListener(
                    MapView.OnDidFinishRenderingFrameListener { _, _, _ -> frames.incrementAndGet() })
                surface.getMapAsync { map = it }
                presentation.setContentView(group)
                presentation.show()
                road.start()
                road.resume()
            }
            await("map startup") { ::map.isInitialized && map.style?.isFullyLoaded == true }
            val part = args.getString("part")
            if (part == null || part == "vehicle") verifyVehicle()
            if (part == null || part == "earth") {
                verifyEarth()
                verifyLongRoute()
            }
            if (part == null || part == "city") inspectCity()
        } finally {
            main {
                if (::road.isInitialized) {
                    road.pause()
                    road.stop()
                    road.destroy()
                }
                window?.dismiss()
            }
            display.release()
            reader.close()
        }
    }
}
