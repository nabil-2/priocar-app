package de.nabil.priocar

import android.animation.ValueAnimator
import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.util.Log
import android.view.InputDevice
import android.view.MotionEvent
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.widget.ImageView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Opt in with -e cameraMotion true on a device with animations enabled and
 * Hamburg tiles available. Samples go in cache/camera-motion/ and cache/camera-recenter/.
 * Uses the actual MapLibre view and pointer events, without GPS or a route.
 *
 * For the website use -e cameraFilm true instead, then pull cache/camera-film/
 * and encode %03d.jpg at 60 fps. The destination and vehicle are simulated.
 * Use -e cameraTilt true for real two-finger gestures on MapLibre, with
 * samples of the trip from flat to tilted and back in cache/camera-tilt/.
 */
@RunWith(AndroidJUnit4::class)
class CameraMotionTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private lateinit var road: NativeRoad
    private lateinit var map: MapLibreMap
    private lateinit var reader: ImageReader
    private val failed = AtomicBoolean()
    private val loaded = AtomicBoolean()
    private var pans = 0
    private val tilts = mutableListOf<Double>()
    private val zooms = mutableListOf<Double>()
    private val choices = mutableListOf<Int>()
    private val arrivals = mutableListOf<Int>()
    private val events = object : RoadEvents {
        override fun tourArrived(flight: Int) { arrivals += flight }
        override fun gesture() { pans++ }
        override fun tilt(degrees: Double) { tilts += degrees }
        override fun zoom(delta: Double) { zooms += delta }
        override fun alternative(index: Int) { choices += index }
        override fun choose(lat: Double, lon: Double) { error("Unexpected long press") }
        override fun failure() { failed.set(true) }
        override fun loaded() { loaded.set(true) }
    }

    private val start = RoadCamera(RoadPoint(53.547333, 9.988389), 18.0, 350.0, 50.0, false, false)
    private val station = RoadCamera(RoadPoint(53.552333, 10.00611), 18.0, 10.0, 0.0, false, true)
    private val townHall = RoadCamera(RoadPoint(53.55044, 9.99204), 17.0, 0.0, 0.0, false, true)
    private fun show(camera: RoadCamera) = road.render(RoadFrame(camera, emptyList(), emptyList()))
    private fun now() = SystemClock.uptimeMillis()

    private fun <T> main(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return checkNotNull(result).getOrThrow()
    }

    // Sample the composed display independently of camera callbacks. Delay
    // compression until after the flight to avoid blocking the renderer.
    private val images = mutableListOf<ByteArray>()
    private val sampleLimit = 24
    private var recording = false
    private var lastSample = 0L

    private fun pixels(keep: Boolean): ByteArray? =
        reader.acquireLatestImage()?.use { frame ->
            if (!keep) return@use null
            val plane = frame.planes.first()
            check(plane.pixelStride == 4)
            val buffer = plane.buffer
            val base = buffer.position()
            val stride = frame.width * 4
            val rgba = ByteArray(stride * frame.height)
            repeat(frame.height) { y ->
                buffer.position(base + y * plane.rowStride)
                buffer.get(rgba, y * stride, stride)
            }
            rgba
        }

    private fun drain() {
        val rgba = pixels(recording && images.size < sampleLimit && now() - lastSample >= 80) ?: return
        lastSample = now()
        images += rgba
    }

    // Style loading and the first visible streets are separate events. The
    // backgrounds of the offscreen display and MapLibre can both be solid.
    private fun hasStreetDetail(frame: ByteArray): Boolean {
        val shades = HashSet<Int>()
        for (y in reader.height / 4 until 3 * reader.height / 4 step 8) {
            for (x in reader.width / 4 until 3 * reader.width / 4 step 8) {
                val i = (y * reader.width + x) * 4
                shades.add((frame[i].toInt() shl 16) or
                    ((frame[i + 1].toInt() and 255) shl 8) or (frame[i + 2].toInt() and 255))
                if (shades.size >= 24) return true
            }
        }
        return false
    }

    private fun awaitStreets() {
        val deadline = now() + 12000
        while (now() < deadline) {
            main { road.view.invalidate() }
            SystemClock.sleep(70)
            if (pixels(true)?.let(::hasStreetDetail) == true) return
        }
        error("No street detail on the initial map")
    }

    private fun save(name: String) {
        val dir = File(app.cacheDir, name)
        check(dir.isDirectory || dir.mkdirs())
        fun sample(index: Int) = File(dir, index.toString().padStart(3, '0') + ".jpg")
        for (index in images.size until sampleLimit) {
            val old = sample(index)
            if (old.isFile) check(old.delete())
        }
        val bitmap = Bitmap.createBitmap(reader.width, reader.height, Bitmap.Config.ARGB_8888)
        images.forEachIndexed { index, pixels ->
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
            sample(index).outputStream().use {
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 95, it))
            }
        }
        bitmap.recycle()
        check(images.distinctBy { it.contentHashCode() }.size >= 3) { "No distinct intermediate frames" }
        images.clear()
    }

    private fun await(label: String, timeout: Long = 6000, ready: (CameraPosition) -> Boolean) {
        val deadline = now() + timeout
        while (now() < deadline) {
            drain()
            check(!failed.get()) { "MapLibre failed at $label" }
            if (main { ::map.isInitialized && ready(map.cameraPosition) }) return
            SystemClock.sleep(12)
        }
        error("Timed out at $label, last camera: ${main { if (::map.isInitialized) map.cameraPosition else null }}")
    }

    private fun CameraPosition.at(camera: RoadCamera): Boolean {
        val point = target ?: return false
        return abs(point.latitude - camera.target.lat) < .00001 &&
            abs(point.longitude - camera.target.lon) < .00001 &&
            abs(zoom + 1 - camera.zoom) < .01 && abs(tilt - camera.tilt) < .1 &&
            abs((bearing - camera.bearing + 540) % 360 - 180) < .1
    }

    private fun CameraPosition.progress() =
        (checkNotNull(target).longitude - start.target.lon) / (station.target.lon - start.target.lon)

    private fun flight() {
        await("initial map", 30000) { loaded.get() && it.at(start) }
        awaitStreets()
        recording = true
        main { road.view.invalidate() }
        await("first composition") { images.isNotEmpty() }
        val poses = mutableListOf<CameraPosition>()
        main {
            show(station)
            check(map.cameraPosition.at(start)) { "Jumped to station at dispatch" }
        }
        await("station") {
            if (it.progress() in 0.01..0.99) poses += it
            it.at(station)
        }
        val settled = now() + 850
        await("settled station") { now() >= settled && it.at(station) }
        recording = false
        Log.i("CameraMotion", "${images.size} compositions, ${poses.size} intermediate samples")
        save("camera-motion")
        check(poses.distinctBy { it.target }.size >= 3) { "No intermediate positions" }
        check(poses.any { it.zoom + 1 < station.zoom - .5 }) { "No wider view on distant move" }
        check(poses.all { abs((it.bearing + 540) % 360 - 180) < 15 }) { "Long rotation through south" }
        check(poses.any { it.tilt in 1.0..49.0 }) { "Pitch snapped" }
    }

    private fun replaceDestination() {
        main { show(start.copy(animate = true)) }
        await("reselect in flight") { pose ->
            if (pose.progress() !in 0.45..0.9) return@await false
            show(townHall)
            val next = map.cameraPosition
            check(abs(next.progress() - pose.progress()) < .01 && abs(next.zoom - pose.zoom) < .05) {
                "New selection jumped from $pose to $next"
            }
            true
        }
        await("replacement destination") { it.at(townHall) }
    }

    private fun recenter() {
        // The driver is about 190 pixels west of the manually selected centre.
        // A fixed arrow must stay on that street as the camera moves back.
        val point = townHall.target.copy(lon = townHall.target.lon - .002)
        val follow = townHall.copy(target = point, ahead = true, tilt = 50.0)
        val frame = RoadFrame(null, listOf(RoadPin("car", point, "car", 5, 0.0)), emptyList())
        val driver = LatLng(point.lat, point.lon)
        val arrow = main {
            road.render(frame)
            val host = road.view as ViewGroup
            (0 until host.childCount).map(host::getChildAt).filterIsInstance<ImageView>()
                .single { it.visibility == View.VISIBLE && it.drawable != null }
        }
        recording = true
        await("arrow on map") { arrow.width > 0 && images.isNotEmpty() }
        fun verify() {
            val expected = map.projection.toScreenLocation(driver)
            val x = arrow.x + arrow.width / 2f
            val y = arrow.y + arrow.height / 2f
            check(arrow.visibility == View.VISIBLE &&
                abs(x - expected.x) < 3f && abs(y - expected.y) < 3f) {
                "Arrow jumped from $expected to ($x, $y) while recentering"
            }
        }
        main {
            verify()
            road.render(frame.copy(camera = follow))
            verify()
        }
        await("arrow between selection and driver") { pose ->
            val centre = map.projection.toScreenLocation(checkNotNull(pose.target))
            val expected = map.projection.toScreenLocation(driver)
            if (pose.tilt < 2 || abs(centre.x - expected.x) < 36) return@await false
            verify()
            true
        }
        await("driver centred") { it.at(follow) }
        val settled = now() + 400
        await("arrow settled") { now() >= settled && it.at(follow) }
        main { verify() }
        recording = false
        save("camera-recenter")
    }

    private fun interrupt() {
        main { show(station) }
        var down = 0L
        fun touch(action: Int, x: Float) {
            val event = MotionEvent.obtain(down, now(), action, x, reader.height / 2f, 0)
            try { check(road.view.dispatchTouchEvent(event)) } finally { event.recycle() }
        }
        await("drag in flight") {
            if (it.progress() !in 0.35..0.8) return@await false
            check(pans == 0) { "Automatic movement was treated as a gesture" }
            down = now()
            touch(MotionEvent.ACTION_DOWN, 300f)
            true
        }
        val held = main { map.cameraPosition }
        await("holding the map") {
            check(abs(it.progress() - held.progress()) < .01 && abs(it.zoom - held.zoom) < .05) {
                "Camera kept travelling under a finger: $held to $it"
            }
            now() - down >= 150
        }
        main { touch(MotionEvent.ACTION_MOVE, 360f) }
        await("first drag") { now() - down >= 190 }
        main { touch(MotionEvent.ACTION_MOVE, 420f) }
        await("pan without a fling") { now() - down >= 350 }
        main {
            touch(MotionEvent.ACTION_UP, 420f)
            check(pans == 1) { "Expected a single manual pan, got $pans" }
        }
        val end = now() + 1800
        await("after drag") {
            check(it.progress() < .9) { "Previous destination reclaimed the camera" }
            now() >= end
        }
    }

    @Test fun travelReselectAndDrag() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("cameraMotion") == "true")
        withDisplay(start) {
            flight()
            replaceDestination()
            recenter()
            interrupt()
        }
    }

    @Test fun tourAwaitsTheVisibleMapAndOnlyTheCurrentFlightResumesRotation() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("cameraMotion") == "true")
        val frames = RoadFrames()
        fun select(id: Int, stop: RoadCamera) {
            val point = stop.target
            road.render(frames.decode(mapOf(
                "camera" to listOf(point.lat, point.lon, stop.zoom, stop.bearing, stop.tilt, false, true),
                "tourFlight" to id)))
        }
        withDisplay(start) {
            await("tour map", 30000) { loaded.get() && it.at(start) }
            awaitStreets()
            // A visible host does not guarantee that the renderer is making
            // progress. Supply render acknowledgements by hand for this part.
            var moves = 0
            var retries = 0
            var arrived = false
            val origin = MapAim(start.target, start.zoom, start.bearing, start.tilt, 0.0, 0.0)
            val destination = origin.copy(point = station.target)
            var last: MapAim? = null
            val motion = main {
                CameraMotion(road.view, { moves++; last = it }, { retries++ }).also {
                    it.move(origin, destination, true) { arrived = true }
                }
            }
            await("missing frames") {
                check(moves <= 1 && !arrived && motion.running)
                retries >= 3
            }
            await("intermediate frames", 15000) {
                check(!arrived && motion.running)
                if (last == destination) true else {
                    motion.renderedFrame()
                    false
                }
            }
            main {
                check(!arrived && moves >= 4)
                motion.renderedFrame()
            }
            await("final frame acknowledged") { arrived && !motion.running }
            main {
                road.pause()
                select(99, station)
            }
            val pausedUntil = now() + 450
            await("paused while still visible") {
                check(it.at(start) && arrivals.isEmpty())
                now() >= pausedUntil
            }
            main {
                road.view.visibility = android.view.View.INVISIBLE
                select(1, station)
                road.resume()
            }
            // Model a directory covering the map longer than the old timer.
            val covered = now() + 1950
            await("directory") {
                check(it.at(start) && arrivals.isEmpty())
                now() >= covered
            }
            main { road.view.visibility = android.view.View.VISIBLE }
            recording = true
            val intermediate = mutableSetOf<Double>()
            await("directory selection", 20000) {
                if (it.progress() in .005..0.995) intermediate.add(it.progress())
                it.at(station) && arrivals == listOf(1)
            }
            recording = false
            check(intermediate.size >= 3) { "Too few distinct poses: ${intermediate.size}" }
            save("camera-tour")
            main { select(2, start) }
            await("return flight", 12000) { it.progress() in .05..0.96 }
            main {
                val interrupted = map.cameraPosition
                select(3, townHall)
                check(abs(interrupted.progress() - map.cameraPosition.progress()) < .0001)
            }
            await("redirected flight", 20000) { it.at(townHall) && arrivals == listOf(1, 3) }
            main { select(4, start) }
            await("next arrow", 20000) { it.at(start) && arrivals == listOf(1, 3, 4) }
        }
    }

    // Opt in with -e routeAlternatives true to exercise the real MapLibre
    // feature query, stroke ordering and native single-tap recognizer.
    @Test fun previewTapsOnlySelectVisibleAlternatives() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("routeAlternatives") == "true")
        val view = start.copy(zoom = 17.0, bearing = 0.0, tilt = 0.0)
        val p = view.target
        val origin = p.copy(lon = p.lon - .003)
        val split = p.copy(lon = p.lon - .0015)
        val shared = p.copy(lon = p.lon - .00225)
        val destination = p.copy(lon = p.lon + .002)
        val north = p.copy(lat = p.lat + .0006)
        val south = p.copy(lat = p.lat - .0006)
        fun branch(waypoint: RoadPoint) = listOf(origin, split, waypoint, destination)
        fun pixel(point: RoadPoint) = map.projection.toScreenLocation(LatLng(point.lat, point.lon))
        fun tap(point: RoadPoint, expected: List<Int>) {
            main {
                val location = pixel(point)
                val down = now()
                for (action in intArrayOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
                    val event = MotionEvent.obtain(down, now(), action, location.x, location.y, 0)
                    try { check(road.view.dispatchTouchEvent(event)) } finally { event.recycle() }
                }
            }
            val settled = now() + 550
            await("tap on $point") { now() >= settled && choices == expected }
            main { check(pans == 0 && zooms.isEmpty() && tilts.isEmpty()) }
        }
        withDisplay(view) {
            val frame = RoadFrame(null, emptyList(), branch(p),
                alternatives = listOf(branch(north), branch(south)))
            main { road.render(frame) }
            await("preview strokes", 30000) {
                it.at(view) && map.queryRenderedFeatures(pixel(south), "alternatives").isNotEmpty() &&
                    map.queryRenderedFeatures(pixel(shared), "pavement-next-border").isNotEmpty()
            }
            tap(shared, emptyList())
            tap(p, emptyList())
            tap(south, listOf(1))
            main { road.render(frame.copy(route = branch(south),
                alternatives = listOf(branch(p), branch(north)))) }
            await("new route order") {
                map.queryRenderedFeatures(pixel(p), "alternatives").isNotEmpty() &&
                    map.queryRenderedFeatures(pixel(south), "pavement-route-border").isNotEmpty()
            }
            tap(p, listOf(1, 0))
            main { road.render(frame.copy(alternatives = emptyList())) }
            tap(north, listOf(1, 0))
        }
    }

    // Both pointers move in real time. Vary their separation and angle
    // independently of their midpoint so a small twist can accompany tilt.
    private fun twoFingers(
        dy: Float, dx: Float = 0f, twist: Float = 0f, spread: Float = 0f
    ): List<CameraPosition> {
        val down = now()
        val y0 = if (dy < 0) 300f else if (dy > 0) 130f else 240f
        val releases = main { tilts.size }
        fun send(action: Int, t: Float) {
            val count = if (action == MotionEvent.ACTION_DOWN || action == MotionEvent.ACTION_UP) 1 else 2
            val pointers = Array(count) { i -> MotionEvent.PointerProperties().apply {
                id = i
                toolType = MotionEvent.TOOL_TYPE_FINGER
            } }
            val positions = Array(count) { i -> MotionEvent.PointerCoords().apply {
                val side = if (i == 0) -1 else 1
                x = 400f + t * dx + side * (80f + t * spread)
                y = y0 + t * (dy + side * twist)
                pressure = 1f
                size = 1f
            } }
            val packet = if (action == MotionEvent.ACTION_POINTER_DOWN || action == MotionEvent.ACTION_POINTER_UP)
                action or (1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT) else action
            val event = MotionEvent.obtain(down, now(), packet, count, pointers, positions,
                0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
            try { check(road.view.dispatchTouchEvent(event)) } finally { event.recycle() }
        }
        main {
            send(MotionEvent.ACTION_DOWN, 0f)
            send(MotionEvent.ACTION_POINTER_DOWN, 0f)
        }
        val poses = (1..10).map { step ->
            main { send(MotionEvent.ACTION_MOVE, step / 10f) }
            val sample = now() + 24
            await("two fingers down") { now() >= sample }
            main { map.cameraPosition }
        }
        main {
            check(tilts.size == releases) { "Tilt was committed before release" }
            send(MotionEvent.ACTION_POINTER_UP, 1f)
            send(MotionEvent.ACTION_UP, 1f)
        }
        // Include the fallback idle callback used when a gesture cancels
        // the SDK's own tracking. A delayed zoom would reset the chosen pitch.
        val settled = now() + 450
        await("two fingers released") { now() >= settled }
        return poses
    }

    @Test fun cameraTilt() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("cameraTilt") == "true")
        val flat = start.copy(bearing = 0.0, tilt = 0.0)
        withDisplay(flat) {
            await("flat map", 30000) { loaded.get() && it.at(flat) }
            fun swipe(dy: Float, dx: Float, twist: Float): Double {
                val previous = main { tilts.size }
                val poses = twoFingers(dy, dx, twist)
                val angles = poses.map { it.tilt }
                Log.i("CameraMotion", "Two-finger displacement ($dx, $dy), live angles $angles")
                check(angles.distinctBy { it.roundToInt() }.size >= 3 &&
                    angles.zipWithNext().all { (a, b) -> if (dy < 0) b >= a - .1 else b <= a + .1 }) {
                    "Expected continuous tilt while touching the map: $angles"
                }
                val angle = angles.last()
                if (dy < 0) check(angle in 3.0..59.9) { "Expected a custom angle: $angles" }
                else check(angle < .1) { "Map did not flatten: $angles" }
                for (pose in poses) check(pose.at(flat.copy(tilt = pose.tilt))) { "Tilt drifted: $pose" }
                main {
                    check(tilts.size == previous + 1 && abs(tilts.last() - angle) < .1 &&
                        zooms.isEmpty() && pans == 0) { "Tilts $tilts, zooms $zooms, pans $pans" }
                    check(map.cameraPosition.at(flat.copy(tilt = angle))) { "Tilt changed after release" }
                }
                return angle
            }
            awaitStreets()
            recording = true
            swipe(-90f, 0f, 5f)
            swipe(200f, 0f, -4f)
            recording = false
            check(images.all(::hasStreetDetail)) { "Empty map during a two-finger tilt" }
            save("camera-tilt")
            val angle = swipe(-65f, 20f, 3f)
            twoFingers(0f, spread = 78f)
            await("pinch zoom") { zooms.isNotEmpty() }
            main {
                val pose = map.cameraPosition
                check(zooms.single() > .1 && pose.zoom + 1 > flat.zoom + .1 &&
                    tilts.size == 3 && pans == 0 && abs(pose.tilt - angle) < .1) {
                    "Pinch was misclassified: $pose, tilts $tilts, zooms $zooms, pans $pans"
                }
            }
        }
    }

    /** Seek the production animator only in the debug fixture. The time
     * needed to fetch tiles or composite on the emulator never changes the
     * camera path, speed, bearing, padding or timing in the exported clip. */
    private fun seekable(frame: RoadFrame): ValueAnimator = main {
        road.render(frame)
        val motion = NativeRoad::class.java.getDeclaredField("motion").apply {
            isAccessible = true
        }.get(road)
        val animation = CameraMotion::class.java.getDeclaredField("animator").apply {
            isAccessible = true
        }.get(motion) as ValueAnimator
        animation.pause()
        animation
    }

    private val mapFrame = AtomicLong()
    private val textureFrame = AtomicLong()

    private fun observeMap() {
        val host = road.view as ViewGroup
        val surface = (0 until host.childCount).map(host::getChildAt).filterIsInstance<MapView>().single()
        surface.addOnDidFinishRenderingFrameListener(
            MapView.OnDidFinishRenderingFrameListener { _, _, _ -> mapFrame.incrementAndGet() }
        )
        val texture = surface.renderView as TextureView
        val original = checkNotNull(texture.surfaceTextureListener)
        texture.surfaceTextureListener = object : TextureView.SurfaceTextureListener by original {
            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
                original.onSurfaceTextureUpdated(surface)
                textureFrame.incrementAndGet()
            }
        }
    }

    // The first queued texture can be from the previous camera. Request
    // another rendering of this exact pose, then a fresh display composition.
    private fun compose(bitmap: Bitmap) {
        repeat(2) { pass ->
            val before = main {
                val counts = mapFrame.get() to textureFrame.get()
                map.triggerRepaint()
                counts
            }
            val earliest = now() + if (pass == 0) 60 else 0
            await("map texture") {
                now() >= earliest && mapFrame.get() > before.first && textureFrame.get() > before.second
            }
        }
        drain()
        road.view.postInvalidateOnAnimation()
        val deadline = now() + 5000
        while (now() < deadline) {
            val rgba = pixels(true)
            if (rgba != null) {
                bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
                return
            }
            SystemClock.sleep(6)
        }
        error("No composed image for current camera")
    }

    @Test fun cameraFilm() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("cameraFilm") == "true")
        val driver = RoadPoint(53.5474055, 9.9879225)
        val follow = RoadCamera(driver, 17.85, 104.65, 50.0, ahead = true, animate = true)
        val goal = station.copy(zoom = 16.0, bearing = 0.0)
        val pins = listOf(RoadPin("goal", goal.target, "goal", 4, 0.0),
            RoadPin("car", driver, "car", 5, follow.bearing))
        fun scene(camera: RoadCamera) = RoadFrame(camera, pins, emptyList())
        withDisplay(follow.copy(animate = false)) {
            val dir = File(app.cacheDir, "camera-film")
            check(dir.isDirectory || dir.mkdirs())
            dir.listFiles()?.filter { it.name.matches(Regex("[0-9]{3}[.]jpg")) }?.forEach { check(it.delete()) }
            val bitmap = Bitmap.createBitmap(reader.width, reader.height, Bitmap.Config.ARGB_8888)
            await("initial map", 30000) { loaded.get() && it.at(follow) }
            main { observeMap() }
            // Warm both ends before recording so that both street labels
            // and the goal's GeoJSON layer have finished loading.
            for (camera in listOf(goal, follow)) {
                main { road.render(scene(camera.copy(animate = false))) }
                val warm = now() + 1800
                await("map tiles") { now() >= warm && it.at(camera) }
            }
            var index = 0
            fun capture(hold: Int = 0) {
                val points = main {
                    pins.map { map.projection.toScreenLocation(LatLng(it.point.lat, it.point.lon)) }
                }
                // Verify both the real projected pin and the arrow overlay
                // in the composite, not just their requested coordinates.
                val deadline = now() + 4000
                while (true) {
                    compose(bitmap)
                    val aligned = points.indices.all { i ->
                        val x = points[i].x.roundToInt()
                        val y = points[i].y.roundToInt() - if (i == 0) 20 else 0
                        if (x !in 24 until bitmap.width - 24 || y !in 24 until bitmap.height - 24) return@all true
                        (-8..8 step 2).any { dy -> (-8..8 step 2).any { dx ->
                            val color = bitmap.getPixel(x + dx, y + dy)
                            if (i == 0) Color.red(color) > 180 && Color.green(color) < 110
                            else Color.blue(color) > 180 && Color.red(color) < 100
                        } }
                    }
                    if (aligned) break
                    check(now() < deadline) { "Missing marker at frame $index, expected $points" }
                }
                fun next() = File(dir, (index++).toString().padStart(3, '0') + ".jpg")
                val image = next()
                image.outputStream().buffered().use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, 97, it)) }
                repeat(hold) { image.copyTo(next()) }
            }
            capture(17)
            for (camera in listOf(goal, follow)) {
                val animator = seekable(scene(camera))
                val duration = animator.duration
                val frames = (duration * .06).roundToInt()
                for (i in 1..frames) {
                    main { animator.currentPlayTime = (duration * i + frames / 2) / frames }
                    capture(if (i < frames) 0 else if (camera == goal) 38 else 18)
                    if (index % 15 == 0) Log.i("CameraMotion", "Film frame $index")
                }
                main {
                    check(map.cameraPosition.at(camera)) { "Film missed $camera" }
                    animator.cancel()
                }
            }
            bitmap.recycle()
            Log.i("CameraMotion", "$index frames at 60 fps in $dir")
        }
    }

    private fun withDisplay(initial: RoadCamera, test: () -> Unit) {
        check(ValueAnimator.areAnimatorsEnabled()) { "Enable system animations for the flight test" }
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        reader = ImageReader.newInstance(800, 480, PixelFormat.RGBA_8888, 3)
        reader.use {
            val display = checkNotNull(manager.createVirtualDisplay(
                "PrioCar camera", reader.width, reader.height, 160, reader.surface, flags))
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
                    presentation.setContentView(road.view)
                    presentation.show()
                    road.start()
                    road.resume()
                    show(initial)
                }
                test()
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
                } finally {
                    display.release()
                }
            }
        }
    }
}
