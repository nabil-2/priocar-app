package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.PointF
import android.graphics.RectF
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
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import org.maplibre.geojson.Polygon
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.*

/** Present in debug builds only. Counters do not include positions or IDs. */
internal object DistrictProbe {
    external fun snapshot(): IntArray
}

/** Opt in with -e composite true. Capture actual GPU output, including
 * occlusion by a known wall on the water, independent of changes in OSM. */
@RunWith(AndroidJUnit4::class)
class MapCompositionTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val failed = AtomicBoolean()
    private val frames = AtomicInteger()
    private val complete = AtomicBoolean()
    private lateinit var reader: ImageReader
    private lateinit var road: NativeRoad
    private lateinit var surface: MapView
    private lateinit var map: MapLibreMap
    private val events = object : RoadEvents {
        override val watchBounds = InstrumentationRegistry.getArguments().getString("part") == "access"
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

    private fun capture(label: String, settle: Long = 850L, tiles: Boolean = false): Bitmap {
        val minTime = SystemClock.elapsedRealtime() + settle
        val before = frames.get()
        await(label, if (tiles) 75000L else 35000L) {
            map.triggerRepaint()
            (!tiles || complete.get()) && frames.get() >= before + 3 && SystemClock.elapsedRealtime() >= minTime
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

    private fun frame(label: String, input: RoadFrame, night: Boolean = false, settle: Long = 850L,
                      tiles: Boolean = false): Bitmap {
        main {
            road.appearance(night)
            road.render(input)
        }
        await(label) {
            val style = map.style
            style?.isFullyLoaded == true && style.getLayer("earth") != null &&
                (input.avatar == "arrow" || road.avatar.hasPixels)
        }
        return capture(label, settle, tiles)
    }

    private fun position(label: String, image: Bitmap, point: RoadPoint? = null): Int {
        // The followed point is always at the centre of the padded viewport.
        // Querying it from a later animation frame would measure camera motion
        // between frames rather than the alignment of the rendered car.
        var x = image.width / 2
        var y = (image.height * .69).roundToInt()
        if (point != null) main {
            val pixel = map.projection.toScreenLocation(LatLng(point.lat, point.lon))
            x = pixel.x.roundToInt()
            y = pixel.y.roundToInt()
        }
        var count = 0
        var sum = 0L
        var rows = 0L
        for (i in max(0, x-70)..min(image.width-1, x+70)) {
            for (j in max(0, y-65)..min(image.height-1, y+65)) {
                val rgb = image.getPixel(i,j)
                if (Color.red(rgb) > 95 && Color.red(rgb) > Color.green(rgb) * 1.65 &&
                    Color.red(rgb) > Color.blue(rgb) * 1.45) {
                    count++
                    sum += i
                    rows += j
                }
            }
        }
        if (count > 30) {
            val centre = sum.toDouble() / count
            assertEquals("Vehicle x in $label", x.toDouble(), centre, 8.0)
            assertEquals("Vehicle y in $label", y.toDouble(), rows.toDouble()/count, 8.0)
        }
        return count
    }

    /** Measure both objects in a single frame, without relying on the
     * UI thread's idea of the current camera or its animation progress. */
    private fun alignment(image: Bitmap): Double {
        val cx = image.width/2
        val cy = image.height/2
        fun roadCentre(y: Int): Double {
            val strip = (cx-245..cx+245).filter { x ->
                val color = image.getPixel(x,y)
                Color.red(color) < 80 && Color.blue(color) > 180 && Color.green(color) < 175
            }
            assertTrue("Missing blue road at row $y", strip.size >= 3)
            return strip.average()
        }
        // Perspective keeps a straight road straight. Interpolate through
        // the two rows where the vehicle does not cover the ground.
        val roadCentre = (roadCentre(cy-55) + roadCentre(cy+55)) / 2
        var n = 0
        var sum = 0L
        for (x in cx-245..cx+245) for (y in cy-40..cy+40) {
            val color = image.getPixel(x,y)
            if (Color.red(color) > 125 && Color.green(color) < 80 && Color.blue(color) < 80) {
                n++
                sum += x
            }
        }
        assertTrue("No red car while panning", n > 35)
        assertEquals("Vehicle drifting across road", roadCentre, sum.toDouble()/n, 6.0)
        return roadCentre
    }

    private val p = RoadPoint(53.56630, 10.0084) // Außenalster
    private val driver = RoadPin("car", p, "car", 5, 0.0)

    private fun input(dx: Double) = RoadFrame(
        RoadCamera(p.copy(lon = p.lon + dx), 19.35, 0.0, 55.0, false, false),
        listOf(driver), emptyList(), avatar = "golf6r", vehiclePaint = 0xfc1814)

    private fun verifyVehicle() {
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
            main { sample = (surface.renderView as TextureView).bitmap }
            val image = checkNotNull(sample)
            assertTrue("Vehicle slipped away during follow step $i", position("step-$i", image) > 35)
            image.recycle()
        }
    }

    // GeoJSON is tiled asynchronously. Wait for the new geometry on both
    // sides of the car before checking actual GPU pixels, even on a slow GPU.
    private fun onRoad(label: String, frame: RoadFrame): Bitmap {
        val hasVehicle = frame.pins.any { it.id == "car" }
        main { road.render(frame) }
        await(label) {
            map.triggerRepaint()
            val path = frame.route
            (!hasVehicle || road.avatar.hasPixels) && listOf(.375, .625).all { t ->
                val a = path.first()
                val b = path.last()
                val point = map.projection.toScreenLocation(
                    LatLng(a.lat + t*(b.lat-a.lat), a.lon + t*(b.lon-a.lon)))
                map.queryRenderedFeatures(point, "pavement-next-border").isNotEmpty()
            }
        }
        return capture(label, 1500)
    }

    private fun verifyOrientation() {
        val here = p.copy(lon = p.lon + .00019)
        val command = RoadCamera(here, 19.35, 40.0, 52.0, false, false)
        val pose = input(0.0).copy(camera = command)
        main {
            road.render(pose)
            // Simulate an SDK gesture that still has an outstanding idle.
            val gestures = checkNotNull((road.view as RoadTouch).gestures)
            gestures.scroll()
            assertTrue(gestures.active)
            assertTrue(road.orient(true, null))
            assertFalse(gestures.active)
        }
        await("compass during inertia") {
            val view = map.cameraPosition
            abs(wrapDegrees(view.bearing)) < .1 && abs(view.tilt - 52) < .1
        }
        main {
            assertEquals(here.lon, checkNotNull(map.cameraPosition.target).longitude, 1e-6)
            road.render(pose.copy(camera = null, approachingStop = true))
            assertTrue(road.avatar.active)
            assertTrue(road.orient(false, 0.0))
            assertFalse(road.avatar.active)
        }
        await("pitch interrupts approach") { map.cameraPosition.tilt < .1 }
        main {
            assertEquals(here.lon, checkNotNull(map.cameraPosition.target).longitude, 1e-6)
            road.render(pose.copy(camera = null))
        }
    }

    // A native circle and the upright lamp share an independently projected
    // geographic point. Read both centres from *one* texture, even in flight.
    // Comparing a screenshot with the next UI camera pose can hide jitter.
    private fun anchoredLens(image: Bitmap, green: Boolean): Double {
        val pixels = IntArray(image.width * image.height)
        image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        var left = image.width
        var top = image.height
        var right = 0
        var bottom = 0
        var n = 0
        var x = 0.0
        var y = 0.0
        var stale = 0
        for (i in pixels.indices) {
            val r = Color.red(pixels[i])
            val g = Color.green(pixels[i])
            val b = Color.blue(pixels[i])
            if (r > 245 && g < 12 && b > 245) {
                left = min(left, i % image.width)
                right = max(right, i % image.width)
                top = min(top, i / image.width)
                bottom = max(bottom, i / image.width)
            }
            val stop = r > 245 && g in 51..63 && b in 69..81
            val go = r in 15..30 && g in 230..244 && b in 139..153
            if (if (green) go else stop) {
                n++
                x += i % image.width
                y += i / image.width
            } else if (stop || go) stale++
        }
        check(right - left > 40 && bottom - top > 40) { "Missing map reference" }
        assertTrue("Active lamp pixels: $n", n > 40)
        assertEquals("Stale lamp pixels", 0, stale)
        val cx = (left + right) * .5
        val cy = (top + bottom) * .5
        val size = (42 * surface.resources.displayMetrics.density).roundToInt()
        assertEquals("horizontal alignment", cx, x / n, 2.0)
        assertEquals("vertical alignment", cy + (if (green) 11.9 else -11.9) * size / 48, y / n, 2.0)
        return cx
    }

    private fun verifySignals() {
        for (night in listOf(false, true)) {
            val mode = if (night) "night" else "day"
            val pin = RoadPin("light", p, "green", 3, 0.0)
            val camera = RoadCamera(p.copy(lon = p.lon - .00018), 19.35, 18.0, 55.0, false, false)
            val first = RoadFrame(camera, listOf(pin), emptyList())
            frame("lamp-$mode", first, night).recycle()
            main {
                val style = checkNotNull(map.style)
                val point = Feature.fromGeometry(Point.fromLngLat(p.lon, p.lat))
                style.addSource(GeoJsonSource("reference", FeatureCollection.fromFeature(point)))
                style.addLayerBelow(CircleLayer("reference", "reference").withProperties(
                    circleRadius(36f), circleColor(Color.MAGENTA),
                    circlePitchAlignment("viewport"), circlePitchScale("viewport")
                ), "live-signal")
            }
            // The test marker is a separate, asynchronous GeoJSON source. The
            // custom signal can be visible several frames before its reference.
            await("lamp-$mode reference") {
                map.triggerRepaint()
                map.queryRenderedFeatures(RectF(0f, 0f, surface.width.toFloat(),
                    surface.height.toFloat()), "reference").isNotEmpty()
            }
            val start = capture("lamp-$mode-initial")
            val initial = anchoredLens(start, true)
            start.recycle()
            val end = first.copy(camera = camera.copy(target = p.copy(lon = p.lon + .00019),
                tilt = 22.0, zoom = 18.95, bearing = -32.0, animate = true))
            main { road.render(end) }
            val xs = mutableListOf(initial)
            // Read the animation first. Classifying 576,000 pixels during
            // each sample would consume the animation on a slow host.
            val samples = List(8) {
                reader.acquireLatestImage()?.close()
                SystemClock.sleep(42)
                var sample: Bitmap? = null
                main { sample = (surface.renderView as TextureView).bitmap }
                checkNotNull(sample)
            }
            for (image in samples) {
                xs.add(anchoredLens(image, true))
                image.recycle()
            }
            val stop = end.copy(camera = null, pins = listOf(pin.copy(icon = "red")))
            main { road.render(stop) }
            val last = capture("lamp-$mode-stop")
            val final = anchoredLens(last, false)
            last.recycle()
            assertTrue("Map did not pan $xs", initial - final > 135)
            assertTrue("No moving frame $xs", xs.any { it < initial - 3 && it > final + 3 })
            main {
                val style = checkNotNull(map.style)
                style.removeLayer("reference")
                style.removeSource("reference")
                road.render(first.copy(camera = null, pins = emptyList()))
            }
            val empty = capture("lamp-$mode-cleared")
            val centre = Color.red(empty.getPixel(final.roundToInt(), empty.height / 2))
            assertTrue("Map was not drawn", centre > 0)
            empty.recycle()
        }
        main { road.appearance(false) }
        await("day style") { map.style?.isFullyLoaded == true && map.style?.getLayer("live-signal") != null }
    }

    private fun verifyPhoneDock() {
        // An approaching light may be off-screen after an extreme manual
        // zoom. Partial docking would leave it behind the top/right rail.
        val pin = RoadPin("light",p.copy(lon=p.lon+.02,lat=p.lat+.02),"green",3,0.0)
        val follow = input(0.0).copy(pins=listOf(driver,pin))
        frame("dock-follow", follow).recycle()
        val group = road.view as ViewGroup
        val dp = surface.resources.displayMetrics.density
        for ((index, frame) in listOf(
            follow.copy(approachingStop=true, focusTop=84f,focusBottom=18f,focusRight=48f),
            follow.copy(focus=true, focusTop=24f,focusBottom=38f,focusRight=48f),
            follow.copy(focus=true, focusTop=24f,focusBottom=38f,focusLeft=48f),
        ).withIndex()) {
            main { road.render(frame) }
            val after = SystemClock.elapsedRealtime() + 1500
            await("docked lamp $index") {
                map.triggerRepaint()
                val lamp = (0 until group.childCount).map(group::getChildAt)
                    .filterIsInstance<FocusSignal>().singleOrNull()
                SystemClock.elapsedRealtime() >= after && road.avatar.docked && lamp?.isShown == true &&
                    lamp.width * lamp.scaleX > 24f * dp
            }
            main {
                val lamp = (0 until group.childCount).map(group::getChildAt)
                    .filterIsInstance<FocusSignal>().single()
                val x = lamp.x + lamp.width * .5f
                val y = lamp.y + lamp.height * .5f
                val edge = x + lamp.width * lamp.scaleX * .5f
                val upper = y - lamp.height * lamp.scaleY * .5f
                val right = group.width - frame.focusRight * dp
                val lower = upper + lamp.height * lamp.scaleY
                assertTrue("lamp $index edge $edge > $right", edge <= right)
                assertTrue("lamp $index top $upper", upper >= frame.focusTop * dp)
                assertTrue("lamp $index bottom $lower",
                    lower <= frame.focusTop * dp + lamp.height * lamp.scaleY * 1.11f + 1f)
                assertTrue("lamp $index did not reach the safe edge", edge >= right - 19f * dp)
            }
        }
        // The channel retains the last inset values on a focus-only delta.
        frame("dock-return", follow.copy(focusLeft=48f,focusTop=24f,focusBottom=38f), settle=1800).recycle()
        await("phone signal restored") {
            !road.avatar.active && (0 until group.childCount).map(group::getChildAt)
                .filterIsInstance<FocusSignal>().none { it.isShown }
        }
        main {
            val padding = map.cameraPosition.padding
            assertTrue("restored camera kept the focus insets",
                padding == null || padding.size == 4 && padding.all { kotlin.math.abs(it) < .5 })
        }
    }

    private fun verifyPan() {
        val street = listOf(p.copy(lat = p.lat - .0006), p.copy(lat = p.lat + .0006))
        val lateral = input(-.00018).copy(route = street)
        val first = onRoad("pan-start", lateral)
        val initial = alignment(first)
        first.recycle()
        val right = input(.00018)
        main { road.render(right.copy(route = street, camera = checkNotNull(right.camera).copy(animate = true))) }
        for (i in 0..4) {
            reader.acquireLatestImage()?.close()
            SystemClock.sleep(42)
            var sample: Bitmap? = null
            main { sample = (surface.renderView as TextureView).bitmap }
            val image = checkNotNull(sample)
            alignment(image)
            image.recycle()
        }
        val last = capture("pan-end")
        assertTrue("Map did not pan", initial - alignment(last) > 190)
        last.recycle()
    }

    // Sample the exact same wall with the route removed. Check how much
    // of the real surface is visible, including through the old dash gaps.
    private fun throughWall(name: String, shot: Bitmap, input: RoadFrame) {
        main { road.render(input.copy(route = emptyList())) }
        await("unpainted $name") {
            map.triggerRepaint()
            map.queryRenderedFeatures(PointF(shot.width/2f, shot.height/2f),
                "pavement-route", "pavement-next").isEmpty()
        }
        val clean = capture("$name-unpainted")
        var count = 0
        var gaps = 0
        var longest = 0
        for (x in shot.width/2 - 100..shot.width/2 + 100) {
            val a = clean.getPixel(x, shot.height/2)
            val b = shot.getPixel(x, shot.height/2)
            // Projection of the pixel change onto the blue tint, so the
            // measurement works on both grey blocks and surveyed brick.
            val dr = 38 - Color.red(a)
            val dg = 123 - Color.green(a)
            val db = 255 - Color.blue(a)
            val den = dr * dr + dg * dg + db * db
            if (den < 1600) continue
            val alpha = (dr * (Color.red(b) - Color.red(a)) +
                dg * (Color.green(b) - Color.green(a)) +
                db * (Color.blue(b) - Color.blue(a))) / den.toDouble()
            if (alpha in 0.25..0.54) {
                count++
                gaps = 0
            } else longest = max(longest, ++gaps)
        }
        clean.recycle()
        assertTrue("$name needs a continuous translucent route ($count, gap $longest)",
            count >= 185 && longest <= 5)
    }

    private fun verifyNearZoom() {
        // The driver and the projected path must remain centred even once
        // the bumper and the wheels have moved beyond the display edges.
        val density = surface.resources.displayMetrics.density
        var width = 0
        for ((i,zoom) in listOf(20.8, 21.5, 22.25, 23.0, 24.5).withIndex()) {
            val bearing = listOf(0.0, 27.0, 123.0, 210.0, 308.0)[i]
            val a = Math.toRadians(bearing)
            val ppm = VehicleCamera.pixelsPerMetre(p.lat, zoom, density)
            val d = 330.0 / (111319.49 * ppm)
            fun along(sign: Int) = RoadPoint(p.lat + sign*d*cos(a),
                p.lon + sign*d*sin(a)/cos(Math.toRadians(p.lat)))
            val scene = input(0.0).copy(
                camera = RoadCamera(p,zoom,bearing,if(i%2==0) 48.0 else 0.0,false,false),
                pins = listOf(driver.copy(rotation = bearing)),
                route = listOf(along(-1),along(1)))
            val label = "near-$zoom"
            val shot = onRoad(label,scene)
            main { assertEquals("Pinch limit",zoom,map.cameraPosition.zoom+1,.04) }
            val centres = mutableListOf<Double>()
            var reach = 0
            for (y in 5 until shot.height-5 step 3) {
                var lo = shot.width
                var hi = 0
                for (x in 0 until shot.width) {
                    val pixel = shot.getPixel(x,y)
                    if (Color.red(pixel) > 102 && Color.green(pixel) < 79 && Color.blue(pixel) < 79) {
                        lo = min(lo,x)
                        hi = max(hi,x)
                    }
                }
                if (hi-lo > 24) {
                    reach = max(reach,hi-lo)
                    centres.add((lo+hi)*.5)
                }
            }
            assertTrue("Car width $reach after $width at zoom $zoom",reach >= width*0.93 && reach > 40)
            assertTrue("Red vehicle body missing in $label",centres.size > 6)
            centres.sort()
            assertEquals("Ground position at zoom $zoom",shot.width*.5,
                centres[centres.size/2],max(5.0,reach*.035))
            if (i == 4) {
                assertTrue("Model still fits the safe area",reach > shot.width*.35)
            }
            width = reach
            shot.recycle()
        }
    }

    // Keep this last. A synthetic road in the lake makes the offset
    // reproducible even after the underlying public tiles change.
    private fun verifyFreeZoom() {
        val raw = p.copy(lon = p.lon + 3.0/(111319.49*cos(Math.toRadians(p.lat))))
        fun fix(here: RoadPoint, zoom: Double) = input(0.0).copy(
            camera = RoadCamera(here,zoom,0.0,0.0,false,false),
            pins = listOf(driver.copy(point = here)),speedMps = 3.0,
            streetAccuracy = 4.0,streetCourse = 0.0)
        val start = fix(raw,19.5)
        frame("free-before",start,settle = 450).recycle()
        main {
            val style = checkNotNull(map.style)
            assertTrue(style.removeLayer("street"))
            style.addSource(GeoJsonSource("test-road",LineString.fromLngLats(listOf(
                Point.fromLngLat(p.lon,p.lat-.0008),Point.fromLngLat(p.lon,p.lat+.0008)))))
            style.addLayerBelow(LineLayer("street","test-road").withProperties(
                lineWidth(8f),lineColor(Color.GRAY)),"pavement-next-border")
        }
        await("free-road") {
            map.triggerRepaint()
            map.queryRenderedFeatures(map.projection.toScreenLocation(LatLng(p.lat,p.lon)),"street").isNotEmpty()
        }
        val late = start.copy(camera = null)
        frame("free-late",late,settle = 800).recycle()
        fun centred(point: RoadPoint) = main {
            val target = checkNotNull(map.cameraPosition.target)
            assertEquals("free camera longitude",point.lon,target.longitude,.000004)
            assertEquals("free camera latitude",point.lat,target.latitude,.000002)
        }
        centred(p)
        frame("free-close",fix(raw,24.5),settle = 640).recycle()
        val moved = raw.copy(lat = p.lat+.000006)
        val narrow = fix(moved,24.5)
        val shot = frame("free-24.5",narrow,settle = 820)
        centred(moved.copy(lon = p.lon))
        main {
            val projected = map.projection.toScreenLocation(LatLng(moved.lat,moved.lon))
            assertTrue("The raw fix should be beyond the visible map",projected.x > shot.width)
        }
        // Looking straight down, the windscreen occupies the front part
        // of this crop. Check the lateral body axis on multiple roof rows.
        // The camera's latitude and longitude were checked separately above.
        var roofRows = 0
        for (y in shot.height/2 until shot.height*9/10 step 8) {
            fun paint(x: Int): Boolean {
                val color = shot.getPixel(x,y)
                return Color.red(color) > 102 && Color.green(color) < 79 && Color.blue(color) < 79
            }
            val left = (0 until shot.width).firstOrNull(::paint) ?: continue
            val right = (shot.width-1 downTo 0).first(::paint)
            if (right-left > shot.width*.35) {
                assertEquals("Lateral centre on roof row $y",shot.width*.5,(left+right)*.5,8.0)
                roofRows++
            }
        }
        assertTrue("Free driving roof not visible",roofRows >= 20)
        shot.recycle()
        frame("free-parked",narrow.copy(camera = null,speedMps = 0.0),settle = 810).recycle()
        centred(moved)
    }

    // Compare the rendered road against the same view with no guidance.
    // Water gives a uniform background for the colour projection. Do not
    // assume a particular frozen map palette or RGB blending space.
    private fun verifyRouteFade() {
        val zoom = 20.0
        val ppm = VehicleCamera.pixelsPerMetre(p.lat, zoom, surface.resources.displayMetrics.density)
        val path = listOf(p.copy(lat = p.lat - .0003), p, p.copy(lat = p.lat + .001))
        val scene = input(0.0).copy(camera = RoadCamera(p, zoom, .0, .0, false, false))
        for (night in listOf(false, true)) {
            val name = if (night) "night" else "day"
            val background = frame("empty-$name", scene, night, tiles = true)
            val shot = frame("fade-$name", scene.copy(route = path, guidance = true), night)
            var front = 0.0
            main { front = checkNotNull(road.avatar.bumperMetres(zoom)) }
            val fade = checkNotNull(RouteFade.create(path, p, front, null))
            fun delta(at: Double): DoubleArray {
                val y = shot.height / 2 - (at * ppm).roundToInt()
                val out = DoubleArray(3)
                for (dx in -2..2) {
                    val x = shot.width / 2 + dx
                    val a = background.getPixel(x,y)
                    val b = shot.getPixel(x,y)
                    out[0] += Color.red(b) - Color.red(a)
                    out[1] += Color.green(b) - Color.green(a)
                    out[2] += Color.blue(b) - Color.blue(a)
                }
                return out
            }
            val full = delta(fade.cut + fade.length * 1.15)
            val length = full.sumOf { it * it }
            assertTrue("No guidance line in $name", length > 250 * 250)
            fun contribution(at: Double): Double {
                val difference = delta(at)
                return full.indices.sumOf { full[it] * difference[it] } / length
            }
            assertEquals("Asphalt behind vehicle in $name", .0, contribution(-front * 1.35), .06)
            val samples = (0..4).map { contribution(fade.cut + .25 * it * fade.length) }
            assertTrue("Low opacity at bumper in $name $samples", samples.first() < .1)
            assertTrue("Full colour in $name $samples", samples.last() > .88)
            assertTrue("Smooth transition in $name $samples",
                samples.zipWithNext().all { (a,b) -> b - a in .022.. .62 })
            shot.recycle()
            background.recycle()
        }
    }

    private fun verifyRouteWidth() {
        // A straight line on the lake, perpendicular to a scan through the
        // camera centre. Pitch changes the apparent length, not this width.
        val density = surface.resources.displayMetrics.density
        for (zoom in listOf(17.0, 19.35, 20.5, 21.75, 22.5)) {
            val offset = 80 / (111320 * VehicleCamera.pixelsPerMetre(p.lat, zoom, density))
            val scene = RoadFrame(RoadCamera(p, zoom, 0.0, 55.0, false, false), emptyList(),
                listOf(p.copy(lat = p.lat - offset), p.copy(lat = p.lat + offset)))
            val name = "lane-$zoom"
            val shot = onRoad(name, scene)
            val middle = shot.width / 2
            val half = VehicleCamera.lanePixels(zoom, density).coerceAtLeast(11.0 * density) / 2.0
            for (sign in listOf(-1, 1)) {
                var radius = 0
                while (radius < middle) {
                    val pixel = shot.getPixel(middle + sign * radius, shot.height/2)
                    if (Color.red(pixel) > 85 || Color.blue(pixel) < 120) break
                    radius++
                }
                assertEquals(name, half, radius.toDouble(), max(3.0, half * .07))
            }
            shot.recycle()
        }
    }

    private fun verifyOcclusion() {
        val path = listOf(p.copy(lon = p.lon - .0006), p.copy(lon = p.lon + .0006))
        val at = input(0.0).copy(route = path)
        val exposed = onRoad("approach", at)
        assertTrue("Car must be visible before the wall", position("approach", exposed, p) > 35)
        for (x in exposed.width/2 - 100..exposed.width/2 - 45) {
            val pixel = exposed.getPixel(x, exposed.height / 2)
            assertTrue("A visible route must stay solid", Color.blue(pixel) > 180 && Color.red(pixel) < 80)
        }
        exposed.recycle()
        main {
            val style = checkNotNull(map.style)
            val points = listOf(-.00025 to -.00017, .00025 to -.00017,
                .00025 to -.00009, -.00025 to -.00009, -.00025 to -.00017)
                .map { (x,y) -> Point.fromLngLat(p.lon+x, p.lat+y) }
            val wall = Feature.fromGeometry(Polygon.fromLngLats(listOf(points)))
            style.addSource(GeoJsonSource("occluder", FeatureCollection.fromFeature(wall)))
            style.addLayerAbove(FillExtrusionLayer("occluder", "occluder").withProperties(
                fillExtrusionBase(0f), fillExtrusionHeight(26f), fillExtrusionOpacity(1f),
                fillExtrusionColor(Color.rgb(178,181,183))), "buildings")
        }
        await("test facade") {
            map.triggerRepaint()
            map.queryRenderedFeatures(RectF(0f,0f,surface.width.toFloat(),surface.height.toFloat()),
                "occluder").isNotEmpty()
        }
        val behind = capture("occluded", 1800)
        val wallPixel = behind.getPixel(behind.width/2 + 60, behind.height/2 + 24)
        assertTrue("Expected a grey wall between camera and car",
            abs(Color.red(wallPixel) - Color.blue(wallPixel)) < 22)
        assertTrue("A vehicle must not paint through a facade", position("occluded", behind, p) < 12)
        throughWall("occluded", behind, at)
        behind.recycle()
        // Put the stroke under the footprint in plan view. Even on
        // narrow streets the full line and both edges must stay intact.
        val level = p.copy(lat = p.lat - .00013)
        val overview = at.copy(camera = RoadCamera(level, 19.35, 0.0, 0.0, false, false),
            pins = emptyList(), route = path.map { it.copy(lat = level.lat) })
        val top = onRoad("flat-route", overview)
        throughWall("flat", top, overview)
        top.recycle()
        fun assertStrokeLayers(tint: String) {
            val style = checkNotNull(map.style)
            for (id in listOf("next", "next-border", "route", "route-border")) {
                assertNull(style.getLayer("flat-$id"))
                assertEquals(id, tint, style.getLayer(id)?.visibility?.value)
            }
        }
        main {
            assertStrokeLayers("visible")
            road.render(overview.copy(buildings3d = false))
            assertStrokeLayers("none")
        }
        onRoad("tilted-again", at).recycle()
        main {
            val style = checkNotNull(map.style)
            assertStrokeLayers("visible")
            style.removeLayer("occluder")
            style.removeSource("occluder")
        }
        val exposedAgain = capture("exposed-again")
        assertTrue("Car did not reappear after removing the wall", position("after", exposedAgain, p) > 35)
        exposedAgain.recycle()
        val night = frame("night-car", input(0.0), night = true, settle = 1800)
        assertTrue("Night style lost the vehicle", position("night", night, p) > 35)
        night.recycle()
    }

    private fun verifyAccess() {
        val a = p.copy(lat = p.lat+.00024,lon = p.lon-.00079)
        val b = p.copy(lon = p.lon-.00030)
        val c = p.copy(lon = p.lon+.00030)
        val d = p.copy(lat = p.lat-.00024,lon = p.lon+.00079)
        val links = listOf(listOf(a,b),listOf(d,c))
        val data = RoadFrame(RoadCamera(p,18.3,0.0,0.0,false,false),
            listOf(driver.copy(point=a,rotation=90.0),RoadPin("goal",d,"goal",4,0.0)),
            listOf(b,c),access = links)
        fun count(id: String) = map.queryRenderedFeatures(RectF(0f,0f,
            surface.width.toFloat(),surface.height.toFloat()),id).size
        for (night in listOf(false,true)) {
            val label = if (night) "night" else "day"
            val view = data.copy(camera = checkNotNull(data.camera).copy(
                bearing=if (night) 23.0 else 0.0,tilt=if (night) 40.0 else 0.0))
            main {
                road.appearance(night)
                road.render(view)
            }
            await("$label road endpoints") {
                map.triggerRepaint()
                map.style?.isFullyLoaded == true && count("access-dots") >= 18 && count("access-rings") >= 2
            }
            val image = capture("access-$label",480)
            val color = if (night) 0xD7E1EC else 0x45576C
            val centres = mutableListOf<PointF>()
            val sockets = mutableListOf<PointF>()
            main {
                val zoom = (map.cameraPosition.zoom*4).roundToInt()*.25
                for (arc in links) {
                    sockets.add(map.projection.toScreenLocation(
                        LatLng(arc.last().lat,arc.last().lon)))
                    val dots = RoadAccessLayer.samples(arc.first(),arc.last(),zoom)
                    for (dot in dots.drop(2).dropLast(2)) centres.add(
                        map.projection.toScreenLocation(LatLng(dot.lat,dot.lon)))
                }
            }
            val visible = centres.count { q ->
                val x = q.x.roundToInt()
                val y = q.y.roundToInt()
                (x-3..x+3).any { i ->
                    (y-3..y+3).any { j ->
                        if (i !in 0 until image.width || j !in 0 until image.height) false
                        else {
                            val pixel = image.getPixel(i,j)
                            abs(Color.red(pixel)-Color.red(color)) < 14 &&
                                abs(Color.green(pixel)-Color.green(color)) < 14 &&
                                abs(Color.blue(pixel)-Color.blue(color)) < 14
                        }
                    }
                }
            }
            assertTrue("$label access dots $visible/${centres.size}",
                centres.size >= 8 && visible >= .80*centres.size)
            for (q in sockets) {
                val pixel = image.getPixel(q.x.roundToInt(),q.y.roundToInt())
                val expected = if (night) 0x182639 else 0xFFFFFF
                assertTrue("$label road join covered at $q by ${Integer.toHexString(pixel)}",
                    abs(Color.red(pixel)-Color.red(expected)) < 14 &&
                        abs(Color.green(pixel)-Color.green(expected)) < 14 &&
                        abs(Color.blue(pixel)-Color.blue(expected)) < 14)
            }
            image.recycle()
            main { road.render(view.copy(camera = null,access = emptyList())) }
            await("$label access cleared") {
                map.triggerRepaint()
                count("access-dots") == 0 && count("access-rings") == 0
            }
        }
    }

    private fun verifySelection() {
        val scene = RoadFrame(RoadCamera(p,17.2,0.0,0.0,false,false),emptyList(),emptyList())
        frame("pick-start",scene).recycle()
        main {
            val point = checkNotNull(road.pickCentre())
            assertEquals(p.lon,point.lon,.000001)
            assertEquals(p.lat,point.lat,.000001)
        }
        // Padding, bearing, pitch and panning all separate the camera's
        // geographic target from the pixel occupied by the fixed tip.
        val next = p.copy(lat = p.lat-.015,lon = p.lon+.04)
        main { road.viewport(android.graphics.Rect(121,46,915,456),deferPosition = true) }
        frame("pick-adjusted",scene.copy(camera = RoadCamera(next,18.3,124.5,53.0,false,false))).recycle()
        main {
            val point = checkNotNull(road.pickCentre())
            val screen = map.projection.toScreenLocation(LatLng(point.lat,point.lon))
            assertEquals(surface.width*.5,screen.x.toDouble(),.8)
            assertEquals(surface.height*.5,screen.y.toDouble(),.8)
            assertTrue(abs(point.lon-next.lon)+abs(point.lat-next.lat) > .00001)
            road.viewport(android.graphics.Rect(),deferPosition = true)
        }
        frame("pick-world",scene.copy(camera = RoadCamera(next,3.0,0.0,0.0,false,false))).recycle()
        main {
            val point = checkNotNull(road.pickCentre())
            assertEquals(next.lon,point.lon,.001)
            assertEquals(next.lat,point.lat,.001)
        }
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
        val start = RoadPoint(0.0, -32.0)
        val input = RoadFrame(RoadCamera(RoadPoint(0.0, 0.0),2.0,0.0,0.0,false,false),
            listOf(driver.copy(point = start), RoadPin("goal",east,"goal",4,0.0)),
            listOf(west, east), avatar = "golf6r", vehiclePaint = 0xfc1814)
        val image = frame("world-route", input, night = true, settle = 1600, tiles = true)
        assertTrue("Long overview lost the vehicle", position("world", image, start) > 35)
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
            val image = frame(label,input,night,2500, tiles = true)
            if (night) {
                // A successfully loaded dark basemap alone is insufficient.
                // Check actual warm light pixels through all handoffs, from
                // the satellite mosaic to street lamps to façade windows.
                val row = IntArray(image.width)
                var lit = 0
                for (y in 0 until image.height) {
                    image.getPixels(row, 0, image.width, 0, y, image.width, 1)
                    for (rgb in row) {
                        val blue = Color.blue(rgb)
                        if (Color.red(rgb) > 135 && Color.red(rgb) > blue+28 &&
                            Color.green(rgb) > blue+17) lit++
                    }
                }
                assertTrue("Dark gap at $label ($lit warm pixels)", lit > 180)
            }
            image.recycle()
            if (terrain) main { assertTrue("No relief mesh for $label", road.hasTerrainMesh) }
        }
        for (zoom in listOf(4.5, 6.5, 8.0, 10.0, 12.0, 14.0, 15.9, 17.7)) {
            city("lights-$zoom", 53.5498,9.99198,zoom,17.0,if (zoom >= 12) 48.0 else 0.0,true)
        }
        for (angle in listOf(0.0, 72.0, 154.0)) {
            city("speersort-$angle",53.55065,10.0,17.9,angle,53.0,false,true)
        }
    }

    private fun onMap(scale: Int = 1, checks: () -> Unit) {
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        val width = 960 * scale
        val height = 600 * scale
        reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 3)
        val display = checkNotNull(manager.createVirtualDisplay(
            "PrioCar visual checks", width, height, 240 * scale, reader.surface, flags
        ))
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
                    MapView.OnDidFinishRenderingFrameListener { full, _, _ ->
                        complete.set(full)
                        frames.incrementAndGet()
                    })
                surface.getMapAsync { map = it }
                presentation.setContentView(group)
                presentation.show()
                road.start()
                road.resume()
            }
            await("map startup") { ::map.isInitialized && map.style?.isFullyLoaded == true }
            checks()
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

    @Test fun projectedVehicleCoveredRouteTerrainAndGlobe() {
        val args = InstrumentationRegistry.getArguments()
        assumeTrue(args.getString("composite") == "true")
        onMap {
            val part = args.getString("part")
            val allCars = part == null || part == "vehicle"
            if (allCars || part == "tracking") verifyVehicle()
            if (allCars || part == "zoom") verifyNearZoom()
            if (allCars || part == "orientation") verifyOrientation()
            if (allCars || part == "pan") verifyPan()
            if (allCars || part == "signal") verifySignals()
            if (allCars || part == "wall") {
                verifyOcclusion()
                verifyRouteWidth()
            }
            if (allCars || part == "fade") verifyRouteFade()
            if (part == null || part == "selection") verifySelection()
            if (part == null || part == "access") verifyAccess()
            if (part == null || part == "dock") verifyPhoneDock()
            if (part == null || part == "earth") {
                verifyEarth()
                verifyLongRoute()
            }
            if (part == null || part == "city") inspectCity()
            if (allCars || part == "zoom") verifyFreeZoom()
        }
    }

    private fun districtAt(point: RoadPoint, zoom: Double = 18.4, angle: Double = 24.0, tilt: Double = 55.0) =
        RoadFrame(RoadCamera(point, zoom, angle, tilt, false, false), emptyList(), emptyList())

    private fun districtView(name: String, input: RoadFrame, night: Boolean = false, details: Boolean = true): Bitmap {
        val label = "district-$name"
        val before = frames.get()
        val start = SystemClock.elapsedRealtime()
        main {
            road.appearance(night)
            road.render(input)
        }
        // Do not request frames from the test while the loader works.
        // The last upload has to appear even when motion is disabled.
        await(label, 60000) {
            val camera = map.cameraPosition
            val target = checkNotNull(input.camera)
            map.style?.isFullyLoaded == true && frames.get() > before && complete.get() &&
                abs(camera.zoom + 1 - target.zoom) < .05 &&
                abs((camera.target?.latitude ?: 0.0) - target.target.lat) < .0005 &&
                abs((camera.target?.longitude ?: 0.0) - target.target.lon) < .0005 &&
                DistrictProbe.snapshot().let { it[0] > 0 && it[2] == 0 && (it[1] > 0) == details }
        }
        val ms = SystemClock.elapsedRealtime() - start
        val image = capture(label, 600, tiles = true)
        val s = DistrictProbe.snapshot()
        android.util.Log.i("DistrictTest", "$label ${ms}ms visible=${s[0]} detailed=${s[1]} pending=${s[2]} " +
            "overview=${s[3]} detail=${s[4]} panels=${s[5]} glints=${s[6]} faces=${s[7]} errors=${s[8]}")
        assertTrue(label, s[0] > 0)
        assertEquals(label, 0, s[2])
        assertTrue(label, s[4] in 0..24*1024*1024)
        assertEquals(label, 0, s[8])
        if (details) {
            assertTrue(label, s[1] > 0 && s[5] > 100)
        } else {
            assertEquals(label, 0, s[1])
            assertTrue(label, s[3] > 0)
            assertEquals("Stale facade buffers at $label", 0, s[4])
            if (night) assertTrue(label, s[6] > 0)
        }
        return image
    }

    // At these cameras the nearest footprint from the first 50,000 models
    // is over 250 metres away. Reuse them for the public gallery.
    private val residential = linkedMapOf(
        "langenhorn" to districtAt(RoadPoint(53.652163, 10.028899), 18.55, 53.0, 56.0),
        "rahlstedt" to districtAt(RoadPoint(53.593507, 10.158032), 18.7, 186.0, 58.0),
        "rissen" to districtAt(RoadPoint(53.573517, 9.755163), 18.5, 73.0, 53.0),
        "marmstorf" to districtAt(RoadPoint(53.430888, 9.977201), 18.5, 117.0, 56.0),
    )

    @Test fun districtsStreamAcrossZoomAndMapLayers() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("districts") == "true")
        assertNotNull(CityLandmarks.coverage(app.assets))
        onMap {
            val first = RoadPoint(53.576, 9.951)
            val second = RoadPoint(53.551, 9.926)
            val third = RoadPoint(53.5873, 10.044)
            val day = districtView("eimsbuettel", districtAt(first))
            val flat = frame("district-flat", districtAt(first).copy(buildings3d = false), tiles = true)
            var changed = 0
            for (y in 0 until day.height step 3) for (x in 0 until day.width step 3) {
                val a = day.getPixel(x, y)
                val b = flat.getPixel(x, y)
                if (abs(Color.red(a) - Color.red(b)) + abs(Color.green(a) - Color.green(b)) +
                    abs(Color.blue(a) - Color.blue(b)) > 65) changed++
            }
            assertTrue("Switching off buildings did not change the view", changed > 1800)
            day.recycle()
            flat.recycle()
            districtView("ottensen", districtAt(second, 18.9, 111.0)).recycle()
            // Change the requested neighbourhood before all blocks can load.
            for (p in listOf(third, second, first, third, second, first)) {
                main { road.render(districtAt(p, 17.1)) }
                reader.acquireLatestImage()?.close()
                SystemClock.sleep(120)
            }
            districtView("barmbek", districtAt(third, 17.4, 300.0).copy(performanceMode = false)).recycle()
            districtView("harburg", districtAt(RoadPoint(53.46022, 9.9843), 18.5, 33.0)).recycle()
            districtView("bergedorf", districtAt(RoadPoint(53.4888, 10.210), 18.6, 355.0), night = true).recycle()
            for ((id, scene) in residential) {
                districtView(id, scene, night = id == "marmstorf").recycle()
            }
            districtView("langenhorn-night", residential.getValue("langenhorn").copy(performanceMode = false),
                night = true).recycle()
            districtView("night", districtAt(first), night = true).recycle()
            districtView("overview", districtAt(first, 14.6, 27.0, 40.0), night = true, details = false).recycle()
            frame("district-away", districtAt(first, 11.0, 0.0, 0.0), night = true).recycle()
            val outside = DistrictProbe.snapshot()
            assertEquals(0, outside[0])
            assertEquals(0, outside[3])
            assertEquals(0, outside[4])
            districtView("return", districtAt(first), night = true).recycle()
            verifyDistrictDepth()
        }
    }

    private fun verifyDistrictDepth() {
        // Look west across the road in the Altstadt. The eastern facade of
        // the street is the surveyed building DEHHALKAJ0000yv3, roughly
        // eleven metres between the simulated driver and the camera.
        val here = RoadPoint(53.54809918, 9.99687003)
        val drive = input(0.0).copy(
            camera = RoadCamera(here, 19.35, 270.09, 55.0, false, false),
            pins = listOf(driver.copy(point = here, rotation = 180.0)),
            route = listOf(RoadPoint(53.54827895, 9.99687051), RoadPoint(53.54791942, 9.99686956))
        )
        main { road.appearance(false) }
        val open = onRoad("district-open", drive.copy(buildings3d = false))
        assertTrue("No vehicle in the open street", position("district-open", open, here) > 35)
        open.recycle()
        val covered = districtView("covered", drive)
        assertTrue("Vehicle rendered through the survey", position("district-covered", covered, here) < 12)
        throughWall("district-covered", covered, drive)
        covered.recycle()
        val back = onRoad("district-back", drive.copy(buildings3d = false))
        assertTrue("Vehicle did not return", position("district-back", back, here) > 35)
        back.recycle()
    }

    /** Reproducible screenshots with a fixed camera across all display modes.
     * Pass -e gallery all or a comma-separated selection of names. */
    @Test fun hamburgGallery() {
        val requested = InstrumentationRegistry.getArguments().getString("gallery")
        assumeTrue(requested != null)
        val locations = linkedMapOf(
            "innenstadt" to districtAt(RoadPoint(53.55, 9.997), 14.2, 38.0, 52.0),
            "alster" to districtAt(RoadPoint(53.5678, 10.001), 14.8, 208.0, 48.0),
            "westen" to districtAt(RoadPoint(53.576, 9.951), 14.6, 27.0, 40.0),
            "st-georg" to districtAt(RoadPoint(53.5586, 10.01125), 17.85, 1.0, 57.0),
            "eimsbuettel" to districtAt(RoadPoint(53.575, 9.957), 18.7, 64.0, 58.0),
            "ottensen" to districtAt(RoadPoint(53.55292, 9.92832), 18.5, 218.0, 55.0),
            "winterhude" to districtAt(RoadPoint(53.58202, 10.0107), 18.1, 98.0, 57.0),
            "harburg" to districtAt(RoadPoint(53.4617, 9.9810), 18.0, 56.0, 56.0),
            "bergedorf" to districtAt(RoadPoint(53.4888, 10.210), 18.6, 355.0, 55.0),
            "hafencity" to districtAt(RoadPoint(53.5450, 9.99596), 17.7, 52.0, 56.0),
            "wandsbek" to districtAt(RoadPoint(53.57277, 10.06613), 17.7, 291.0, 55.0),
            "harvestehude" to districtAt(RoadPoint(53.58258, 9.98673), 18.85, 23.0, 58.0),
            "sternschanze" to districtAt(RoadPoint(53.5617, 9.9635), 18.3, 60.0, 58.0),
            "altstadt" to districtAt(RoadPoint(53.54812, 9.99663), 17.9, 125.0, 55.0),
            "st-pauli" to districtAt(RoadPoint(53.5535, 9.9650), 18.5, 103.0, 58.0),
        ) + residential
        val wide = linkedMapOf(
            "globus" to districtAt(RoadPoint(25.0, 10.0), 1.0, 0.0, 0.0),
            "asien" to districtAt(RoadPoint(19.0, 108.0), 1.0, 0.0, 0.0),
            "amerika" to districtAt(RoadPoint(12.0, -82.0), 1.0, 0.0, 0.0),
            "europa" to districtAt(RoadPoint(48.0, 12.0), 1.55, 0.0, 0.0),
            "region" to districtAt(RoadPoint(53.55, 9.997), 8.0, 0.0, 0.0),
            "hamburg" to districtAt(RoadPoint(53.55, 9.997), 12.0, 0.0, 0.0),
        )
        val names = if (requested == "all") locations.keys + wide.keys else checkNotNull(requested).split(",")
        require(names.all { it in locations || it in wide })
        onMap(scale = 2) {
            for (mode in listOf("day", "night", "flat")) {
                for (id in names) {
                    if (mode == "flat" && id in wide) continue
                    val input = wide[id] ?: locations.getValue(id)
                    val label = "gallery-$id-$mode"
                    val zoom = checkNotNull(input.camera).zoom
                    val shot = when {
                        id in wide -> frame("district-$label", input, night = mode == "night",
                            settle = 2400, tiles = zoom > 2)
                        mode == "flat" -> frame("district-$label", input.copy(buildings3d = false), tiles = true)
                        else -> districtView(label, input, night = mode == "night", details = zoom > 15.8)
                    }
                    assertEquals(1920, shot.width)
                    assertEquals(1200, shot.height)
                    if (zoom == 1.0) {
                        assertTrue("Space around globe", Color.red(shot.getPixel(10, 10)) < 70)
                        val rim = (shot.width * .5 + shot.height * .43).roundToInt()
                        assertTrue("Globe missing", (rim-14..rim+14).maxOf {
                            Color.blue(shot.getPixel(it, shot.height/2))
                        } > 70)
                    }
                    shot.recycle()
                }
            }
        }
    }
}
