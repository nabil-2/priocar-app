package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.util.Log
import android.view.MotionEvent
import android.view.TextureView
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.abs

/**
 * Optional site footage. Requires the debug app, its instrumentation APK and
 * available Hamburg map tiles. Skip unless explicitly requested via -e film
 * or a preview flag.
 *
 *     adb shell am instrument -w -e class de.nabil.priocar.AvatarFilmTest -e film day \
 *       de.nabil.priocar.test/androidx.test.runner.AndroidJUnitRunner
 *     adb exec-out run-as de.nabil.priocar tar -C cache -cf - film > film.tar
 *     tar xf film.tar
 *     ffmpeg -framerate 60 -i film/%03d.jpg -pix_fmt yuv420p -movflags +faststart film.mp4
 *
 * day = Spider, night = GT3 RS, golf = Golf 6 R in daylight,
 * lamps = Golf 6 R with simulated headlights, brakes and a turn signal at night. Copy each
 * take before the next replaces cache/film/000.jpg ... 959.jpg.
 * Optional -e pick 345,421 captures just those orbit frames with the full
 * approach speed history. Optional -e settleMs 450 increases real wait
 * per frame without changing playback speed. Use -e brakePreview on or off
 * for matched frames without measured lights (automatic night lighting).
 *
 *     adb shell am instrument -w -e class de.nabil.priocar.AvatarFilmTest -e zoomPreview true \
 *       de.nabil.priocar.test/androidx.test.runner.AndroidJUnitRunner
 *     adb exec-out run-as de.nabil.priocar tar -C cache -cf - zoom-preview > zoom-preview.tar
 *
 * Preview files 000..004.jpg show zoom 17.85, 19, 20, 20.5, 21. Default
 * golf6r-day-portrait. Optional -e car g63 -e film night -e landscape true.
 * Use -e junctionPreview true for five north-up junctions at zoom 20.25
 * in cache/junction-preview/golf6r-day-portrait/. Add -e film night to
 * compare the same endpoints using the night style.
 * Substitute -e touchPreview true for the one-finger orbit preview in
 * cache/touch-preview/. Frames 002..005 are the automatic angle, two
 * separate drags and a hands-off hold. Frames 006..011 show tap to return.
 * Add -e routePreview true for the same orbit with a navigation line.
 *
 * -e wiperPreview true captures one simulated sweep at 250 ms intervals
 * from the front quarter in cache/wiper-preview/. Optional -e car rs6,
 * -e landscape true or -e film night. No weather service is contacted.
 *
 * -e roofPreview true captures the Land Cruiser's orbit, a high rear view
 * in all six paints and an open-door comparison in cache/roof-preview/.
 * Runs day and night unless restricted with -e film day or -e film night.
 *
 * Label this as a demo with map
 * attribution on the publishing page. Vehicle movement and the
 * phases are scripted. No live signal, GPS, Flutter controls or screen capture.
 */
@RunWith(AndroidJUnit4::class)
class AvatarFilmTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val loaded = AtomicLong()
    private val failed = AtomicBoolean()
    private var illuminate = false
    private var brakePreview: Int? = null
    private val mapFrame = AtomicLong()
    private val mapTexture = AtomicLong()
    private val carFrame = AtomicLong()
    private lateinit var map: MapLibreMap
    // Recorded on the eastbound carriageway approaching Kleiner Burstah.
    private val here = RoadPoint(53.547365, 9.988268)
    private val stopLine = RoadPoint(53.5473703, 9.9884062)
    private val zoomLevels = doubleArrayOf(17.85, 19.0, 20.0, 20.5, 21.0)
    private var junctionPreview = false
    private var zoomPreview = false
    private var touchPreview = false
    private var routePreview = false
    private var roofPreview = false
    private var wiperPreview = false
    private val preview get() = zoomPreview || touchPreview || roofPreview || wiperPreview
    private val touchTimes = longArrayOf(0, 200, 2300, 2580, 2860, 3760, 4000, 4200, 4400, 4600, 4800, 5500)
    private val touchPoses = mutableListOf<CameraPosition>()
    private var dismissals = 0

    // Centre each view on the joint. The car stays about eight metres
    // back along the approach so the entire road edge remains visible.
    private val junctions = listOf(
        // End and start of the existing Willy-Brandt-Straße zoom segment.
        Triple(RoadPoint(53.547333, 9.988389), RoadPoint(53.547351, 9.988274), 104.65),
        Triple(RoadPoint(53.547478, 9.987456), RoadPoint(53.547497, 9.987337), 104.65),
        // Rödingsmarkt, Kleiner Burstah and its T junction at Großer Burstah.
        Triple(RoadPoint(53.5476005, 9.9865723), RoadPoint(53.547535, 9.9865055), 31.0),
        Triple(RoadPoint(53.5473838, 9.9887985), RoadPoint(53.547456, 9.988789), 175.4),
        Triple(RoadPoint(53.5483846, 9.9886000), RoadPoint(53.5483125, 9.988615), 353.0)
    )

    private fun wiperShot(id: String): RoadFrame {
        val utc = System.currentTimeMillis()
        val weather = RoadWeather(utc, 140.0, 33.0, true, RoadWeather.RAIN, 10.0,
            .9, null, null, null, utc + 60000, utc + 60000, 0, false, false)
        val frame = follow(id, 22.4)
        return frame.copy(camera = checkNotNull(frame.camera).copy(
            bearing = 254.65, tilt = 52.0, ahead = false), weather = weather)
    }

    private fun zoomShot(id: String, index: Int): RoadFrame {
        if (!junctionPreview) return follow(id, zoomLevels[index])
        val (centre, approach, bearing) = junctions[index]
        val camera = RoadCamera(centre, 20.25, 0.0, 0.0, ahead = false, animate = false)
        val car = RoadPin("car", approach, "car", 5, bearing)
        return RoadFrame(camera, listOf(car), emptyList(), avatar = id)
    }

    private fun follow(id: String, zoom: Double): RoadFrame {
        // Midpoint of the recorded eastbound Willy-Brandt-Straße segment
        // (53.547478, 9.987456) to (53.547333, 9.988389). Leave pavement
        // and markings visible without a route stroke, signal or orbit.
        val centre = RoadPoint(53.5474055, 9.9879225)
        val bearing = 104.65
        val camera = RoadCamera(centre, zoom, bearing, 50.0, ahead = true, animate = false)
        val car = RoadPin("car", centre, "car", 5, bearing)
        val route = if (routePreview) listOf(
            RoadPoint(53.547478, 9.987456), centre, RoadPoint(53.547333, 9.988389)
        ) else emptyList()
        return RoadFrame(camera, listOf(car), route, avatar = id)
    }

    // Send real Android pointer packets directly to the presentation's
    // RoadTouch. No device input, Flutter platform view or GPS is required.
    private fun finger(road: NativeRoad, ms: Long, dx: Float = 0f, dy: Float = 0f) {
        val view = road.view
        val moves = if (dx == 0f && dy == 0f) 0 else 8
        val duration = 20L * (moves + 1)
        val down = SystemClock.uptimeMillis() - duration
        for (i in 0..moves + 1) {
            val action = when (i) {
                0 -> MotionEvent.ACTION_DOWN
                moves + 1 -> MotionEvent.ACTION_UP
                else -> MotionEvent.ACTION_MOVE
            }
            val t = if (moves == 0) 0f else i.coerceAtMost(moves).toFloat() / moves
            road.avatar.frameTimeMillis = ms - duration + i * 20L
            val event = MotionEvent.obtain(down, down + i * 20L, action,
                view.width * (.5f + dx * t), view.height * (.5f + dy * t), 0)
            try {
                check(view.dispatchTouchEvent(event)) { "Unconsumed orbit touch at $ms" }
            } finally {
                event.recycle()
            }
            if (action == MotionEvent.ACTION_MOVE) road.avatar.ready()
        }
    }

    private fun touchFrame(road: NativeRoad, id: String, index: Int) {
        val ms = touchTimes[index]
        when (index) {
            3 -> finger(road, ms, .31f, .21f)
            4 -> finger(road, ms, -.17f, -.09f)
            6 -> finger(road, ms)
        }
        road.avatar.frameTimeMillis = ms
        road.render(follow(id, zoomLevels.first()).copy(focus = index in 1..5,
            slowOrbit = InstrumentationRegistry.getArguments().getString("slowOrbit") == "true"))
    }

    private fun verifyTouch() {
        fun angle(i: Int, j: Int) = abs((touchPoses[i].bearing - touchPoses[j].bearing +
            900.0) % 360.0 - 180.0)
        val before = touchPoses[2]
        val first = touchPoses[3]
        val second = touchPoses[4]
        val held = touchPoses[5]
        val end = touchPoses.last()
        check(dismissals == 1) { "Expected only the tap to dismiss, got $dismissals" }
        check(angle(2, 3) > 5 && first.tilt < before.tilt - 2) { "First drag did not change yaw and pitch" }
        check(angle(3, 4) > 5 && second.tilt > first.tilt + 1) { "Reverse drag did not change the view" }
        check(angle(4, 5) < .5 && abs(second.tilt - held.tilt) < .5) { "Manual angle drifted" }
        check(touchPoses[8].zoom < held.zoom && touchPoses[8].zoom > end.zoom) { "No eased return" }
        check(angle(0, 11) < .1 && abs(end.tilt - 50) < .1 &&
            abs(end.zoom + 1 - zoomLevels.first()) < .02) { "Follow camera did not recover" }
    }

    private fun scene(id: String, ms: Long, first: Boolean = false): RoadFrame {
        val phase = when {
            ms < 11900 -> "red"
            ms < 12800 -> "prepare"
            else -> "green"
        }
        // Follow a 2 m/s approach, brake to zero, wait through green and
        // accelerate away. The coordinate and wheel travel use the same path.
        val t = ms / 1000.0
        val braking = (2.0 - t).coerceIn(0.0, 1.6)
        val pulling = (t - 13.6).coerceAtLeast(0.0)
        val distance = -.625 * braking * braking - 2 * (.4 - t).coerceAtLeast(0.0) +
            .625 * pulling * pulling + .5 * pulling
        val speed = braking * 1.25 + if (t >= 13.6) .5 + pulling * 1.25 else 0.0
        val point = RoadPoint(here.lat - distance * .25 / 111319, here.lon + distance * .9682 / 66100)
        val camera = RoadCamera(point, 17.85, 104.5, 50.0, ahead = true, animate = false)
        val vehicle = RoadPin("car", point, "car", 5, 104.5)
        val lamp = RoadPin("light", stopLine, phase, 3, 0.0)
        return RoadFrame(camera, listOf(lamp, vehicle), emptyList(),
            avatar = id, focus = !first && ms in 4000L until 13600L,
            focusTop = 18f, focusBottom = 18f, speedMps = speed,
            // The night demo drives the same measured-lamp path as a real
            // receiver. Brake under deceleration and signal before pulling away.
            vehicleLights = brakePreview ?: if (!illuminate) 0 else
                16 or (if (ms >= 350L) 8 else 0) or
                (if (ms in 400L until 13300L) 4 else 0) or
                (if (ms in 8800L until 14700L && (ms - 8800L) % 720L < 355L) 1 else 0),
            approachingStop = ms in 400L until 4000L)
    }

    private val events = object : RoadEvents {
        override fun gesture() { if (touchPreview) dismissals++ }
        override fun choose(lat: Double, lon: Double) = Unit
        override fun failure() { failed.set(true) }
        override fun loaded() { loaded.set(now()) }
    }

    private fun now() = SystemClock.elapsedRealtime()

    // Keep draining the consumer while the native map and GL worker render.
    // Row padding is device-dependent, including on emulators.
    private class Frames(private val reader: ImageReader) {
        private val width = reader.width
        private val height = reader.height
        private val packed = ByteBuffer.allocateDirect(width * height * 4)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        var count = 0
            private set

        fun poll() {
            reader.acquireLatestImage()?.use { image ->
                val plane = image.planes.first()
                check(plane.pixelStride == 4 && image.width == width && image.height == height)
                val bytes = plane.buffer
                val origin = bytes.position()
                packed.clear()
                for (y in 0 until height) {
                    val offset = origin + y * plane.rowStride
                    bytes.limit(offset + width * 4)
                    bytes.position(offset)
                    packed.put(bytes)
                }
                packed.flip()
                bitmap.copyPixelsFromBuffer(packed)
                count++
            }
        }

        // The GL map thread may swap twice with the same old camera before
        // applying an update. Check a strip of road outside the car and lamp
        // in the actual composite, even when both textures have fired.
        fun roadSignature(): Int {
            var hash = 1
            // The pavement can fill one strip at the broadside view.
            // Include the other verge and vary the sample phase between rows.
            for (y in 36 until height - 24 step 3) {
                if (y in height / 4..height * 4 / 5) continue
                for (x in 16 + y % 5 until width * 3 / 4 step 5) {
                    hash = 31 * hash + bitmap.getPixel(x, y)
                }
            }
            return hash
        }

        fun write(dir: File, number: Int, label: String = number.toString().padStart(3, '0')) {
            check(count > 0)
            val tmp = File(dir, ".frame")
            tmp.outputStream().buffered().use {
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 97, it))
            }
            check(tmp.renameTo(File(dir, "$label.jpg")))
        }
    }

    private inline fun <reified T> child(road: NativeRoad): T {
        val group = road.view as ViewGroup
        return (0 until group.childCount).map { group.getChildAt(it) }.filterIsInstance<T>().single()
    }

    private fun observeTexture(view: TextureView, updates: AtomicLong) {
        val listener = checkNotNull(view.surfaceTextureListener)
        view.surfaceTextureListener = object : TextureView.SurfaceTextureListener by listener {
            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
                listener.onSurfaceTextureUpdated(surface)
                updates.incrementAndGet()
            }
        }
    }

    private fun warmup(road: NativeRoad, frames: Frames) {
        val until = now() + 35000
        while (now() < until) {
            frames.poll()
            check(!failed.get()) { "MapLibre could not load the map" }
            val first = loaded.get()
            if (first != 0L && now() >= first + 4200 && mapFrame.get() >= first && frames.count > 0) break
            SystemClock.sleep(24)
        }
        check(loaded.get() != 0L && mapFrame.get() > 0 && frames.count > 0) {
            "Hamburg tiles or composed frames unavailable"
        }
        instrumentation.runOnMainSync {
            // MapLibre's finished-rendering event can precede the texture by
            // a frame. Watch both actual consumers while preserving listeners.
            observeTexture(child<MapView>(road).renderView as TextureView, mapTexture)
            // The map samples the car texture itself. Observe an actual
            // dequeue in the GL pass, then wait for the composed map frame.
            road.vehicle.observed = { carFrame.incrementAndGet() }
        }
        check(::map.isInitialized && road.avatar.hasPixels) { "No map or vehicle texture after warm-up" }
    }

    private fun take(road: NativeRoad, frames: Frames, dir: File, id: String, wait: Long, from: Int, step: Int) {
        warmup(road, frames)
        val roof = if (roofPreview) LandCruiserRoof() else null
        val pick = if (preview) null else InstrumentationRegistry.getArguments().getString("pick")?.split(',')
            ?.map { it.trim().toInt().also { n -> require(n in 315..812) } }?.toSet()
        var lastRoad: Int? = null
        val count = when {
            wiperPreview -> 5
            roof != null -> roof.shots.size
            junctionPreview -> junctions.size
            zoomPreview -> zoomLevels.size
            touchPreview -> touchTimes.size
            else -> 960
        }
        for (index in 0 until count) {
            // When resuming a capture, initialise the orbit at its original
            // timestamp before seeking to the saved portion of the timeline.
            val ms = (index * 1000L + 30L) / 60L
            if (pick != null || (from in 315..812 && index < from)) {
                if (pick != null && index > pick.maxOrNull()!!) break
                // Wheel rotation integrates every speed sample. Reproduce
                // those without waiting for the intermediate images, then
                // settle each key camera pose before the selected frames.
                if (index <= 120 && index != 24) {
                    instrumentation.runOnMainSync {
                        road.avatar.frameTimeNanos = index * 1_000_000_000L / 60L
                        road.avatar.accept(scene(id, ms))
                    }
                    continue
                }
                if (pick?.contains(index) != true && index != 24 && index != 239 && index != 240 && index != 310) continue
            } else if ((index < from || index % step != 0) && index != 24 && index != 240 && index != 816) continue
            var previousMap = 0L
            var previousCar = 0L
            val shot = roof?.shots?.get(index)
            instrumentation.runOnMainSync {
                previousMap = mapTexture.get()
                previousCar = carFrame.get()
                if (shot != null) {
                    if (shot.label == "sand") {
                        // Drag down once after the complete orbit. All subsequent
                        // paints share this same manual high rear viewing angle.
                        val height = road.view.height.toFloat()
                        val drag = minOf(height, 440f * road.view.resources.displayMetrics.density)
                        finger(road, shot.ms, dy = .49f * drag / height)
                    }
                    road.avatar.frameTimeMillis = shot.ms
                    road.render(follow(id, zoomLevels.first()).copy(focus = true,
                        vehiclePaint = shot.paint, vehicleDoors = shot.doors))
                } else if (wiperPreview) {
                    road.avatar.frameTimeMillis = index * 250L
                    road.render(wiperShot(id))
                } else if (touchPreview) touchFrame(road, id, index) else {
                    road.avatar.frameTimeNanos = index * 1_000_000_000L / 60L
                    road.render(if (zoomPreview) zoomShot(id, index) else scene(id, ms))
                }
                map.triggerRepaint()
            }
            val minimum = now() + if (shot != null && shot.doors != 0) maxOf(wait, 1300L) else wait
            // Stationary bookends and the last sub-tenth-degree change may
            // have no new SurfaceTexture buffer because poses are quantised.
            val moving = when {
                wiperPreview -> true
                roofPreview || zoomPreview -> index != 0
                touchPreview -> index in 2..4 || index in 7..10
                else -> ms in 150L..1930L || ms in 4500L..13583L || ms in 13650L..15850L
            }
            var afterTextures = -1
            var confirmed = false
            var poseSettled = !preview
            var retry = minimum
            while (true) {
                frames.poll()
                val time = now()
                check(time < minimum + 8000) { "Stalled display at frame $index" }
                if (!poseSettled) {
                    // A preview can jump several seconds in one step. The
                    // worker may have latched a fresh paint while the map
                    // still shows the camera from before the orbit/drag.
                    // After settling, require two new map buffers and a
                    // later display composition for this same timestamp.
                    if (time >= minimum && ((roof == null && !wiperPreview) || !moving || carFrame.get() > previousCar)) {
                        instrumentation.runOnMainSync {
                            previousMap = mapTexture.get()
                            map.triggerRepaint()
                        }
                        poseSettled = true
                        retry = time + 350
                    }
                    SystemClock.sleep(8)
                    continue
                }
                if (preview && time >= retry && afterTextures < 0 && mapTexture.get() <= previousMap) {
                    instrumentation.runOnMainSync { map.triggerRepaint() }
                    retry = time + 350
                }
                if (afterTextures >= 0) {
                    if (time >= minimum && frames.count > afterTextures) {
                        if (index !in 315..812 || frames.roadSignature() != lastRoad) break
                        // Stay at this exact timestamp until the map catches
                        // up. A timeout is a bad take, never duplicate it.
                        instrumentation.runOnMainSync {
                            previousMap = mapTexture.get()
                            map.triggerRepaint()
                        }
                        afterTextures = -1
                        continue
                    }
                    if (frames.count == afterTextures) road.view.postInvalidateOnAnimation()
                } else if (mapTexture.get() > previousMap) {
                    if (!confirmed) {
                        // The first queued map buffer can still describe the
                        // preceding camera. Request this exact pose again and
                        // wait for its own texture before accepting an image.
                        instrumentation.runOnMainSync {
                            previousMap = mapTexture.get()
                            map.triggerRepaint()
                        }
                        confirmed = true
                    } else if (!moving || carFrame.get() > previousCar || time >= minimum + 500) {
                        if (moving && carFrame.get() <= previousCar) {
                            Log.w("AvatarFilm", "Unchanged vehicle texture at frame $index")
                        }
                        // Discard any queued image from before the later
                        // texture. Require a subsequent composition pass.
                        frames.poll()
                        afterTextures = frames.count
                        road.view.postInvalidateOnAnimation()
                    }
                }
                SystemClock.sleep(8)
            }
            check(!failed.get() && road.avatar.hasPixels) { "Renderer failed at frame " + index }
            if (wiperPreview) {
                check(carFrame.get() > previousCar) { "Stale vehicle texture at wiper frame $index" }
                instrumentation.runOnMainSync {
                    val camera = map.cameraPosition
                    check(abs(wrapDegrees(camera.bearing - 254.65)) < .1 && abs(camera.tilt - 52) < .1)
                }
                frames.write(dir, index)
                continue
            }
            if (roof != null && shot != null) {
                if (index == 0) continue // begin orbit
                frames.write(dir, index, shot.label)
                check(carFrame.get() > previousCar) { "Stale vehicle texture at ${shot.label}" }
                instrumentation.runOnMainSync {
                    check(road.avatar.active)
                    roof.observe(shot, map.cameraPosition, child<AvatarView>(road))
                }
                roof.sample(shot, frames.bitmap)
                continue
            }
            if (touchPreview) {
                instrumentation.runOnMainSync {
                    val camera = map.cameraPosition
                    touchPoses.add(camera)
                    Log.i("AvatarFilm", "touch $index bearing=${camera.bearing} tilt=${camera.tilt} zoom=${camera.zoom + 1}")
                    if (index == touchTimes.lastIndex) check(!road.avatar.active) { "Orbit still active" }
                }
                frames.write(dir, index)
                continue
            }
            if (zoomPreview) {
                val expected = checkNotNull(zoomShot(id, index).camera)
                instrumentation.runOnMainSync {
                    // The Dart zoom uses a 256 px world, MapLibre uses 512.
                    val camera = map.cameraPosition
                    check(!road.avatar.active && abs(camera.zoom + 1 - expected.zoom) < .02 &&
                        abs(camera.tilt - expected.tilt) < .1) { "Unexpected follow pose at $index: $camera" }
                    if (junctionPreview) {
                        val target = checkNotNull(camera.target)
                        check(abs(target.latitude - expected.target.lat) < .00001 &&
                            abs(target.longitude - expected.target.lon) < .00001) { "Wrong junction at $index" }
                    }
                }
                frames.write(dir, index)
                Log.i("AvatarFilm", "$dir frame $index follow zoom ${expected.zoom}")
                continue
            }
            lastRoad = if (index in 314..812) frames.roadSignature() else null
            if (pick?.contains(index) ?: (index >= from && index % step == 0)) frames.write(dir, index)
            if (index % 20 == 0) Log.i("AvatarFilm", id + " frame " + index + "/960")
        }
        roof?.verify()
        if (touchPreview) verifyTouch()
    }

    @Test fun capture() {
        val args = InstrumentationRegistry.getArguments()
        val mode = args.getString("film")
        junctionPreview = args.getString("junctionPreview") == "true"
        zoomPreview = junctionPreview || args.getString("zoomPreview") == "true"
        touchPreview = args.getString("touchPreview") == "true"
        routePreview = touchPreview && args.getString("routePreview") == "true"
        roofPreview = args.getString("roofPreview") == "true"
        wiperPreview = args.getString("wiperPreview") == "true"
        require(listOf(zoomPreview, touchPreview, roofPreview, wiperPreview).count { it } <= 1) { "Select one preview per run" }
        assumeTrue(preview || mode == "day" || mode == "night" || mode == "golf" || mode == "lamps")
        val wide = args.getString("landscape") == "true"
        if (roofPreview) {
            require(mode == null || mode == "day" || mode == "night")
            for (theme in listOf("day", "night")) {
                if (mode != null && mode != theme) continue
                loaded.set(0)
                mapFrame.set(0)
                record("lc70", theme == "night", wide, 500L)
            }
            return
        }
        brakePreview = when (args.getString("brakePreview")) {
            "on" -> 4
            "off" -> 0
            null -> null
            else -> error("brakePreview must be on or off")
        }
        illuminate = mode == "lamps"
        val night = mode == "night" || illuminate
        val id = if (preview) {
            (args.getString("car") ?: args.getString("vehicle") ?: "golf6r").also {
                require(it in AvatarMesh.models) { "Unknown car $it" }
            }
        } else when (mode) {
            "night" -> "gt3rs"
            "golf", "lamps" -> "golf6r"
            else -> "spider"
        }
        val defaultWait = if (zoomPreview || wiperPreview) 900L else if (touchPreview) 550L else 110L
        record(id, night, wide, defaultWait)
    }

    private fun record(id: String, night: Boolean, wide: Boolean, defaultWait: Long) {
        val args = InstrumentationRegistry.getArguments()
        val wait = (args.getString("settleMs")?.toLongOrNull() ?: defaultWait).coerceIn(65L, 3000L)
        val dir = if (preview) {
            val theme = if (night) "night" else "day"
            val aspect = if (wide) "landscape" else "portrait"
            val kind = when {
                wiperPreview -> "wiper-preview"
                roofPreview -> "roof-preview"
                junctionPreview -> "junction-preview"
                routePreview -> "route-preview"
                touchPreview -> "touch-preview"
                else -> "zoom-preview"
            }
            File(app.cacheDir, "$kind/$id-$theme-$aspect")
        } else File(app.cacheDir, "film")
        check(dir.isDirectory || dir.mkdirs())
        val displays = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        val width = if (wide) 1280 else if (roofPreview) 1024 else 720
        val height = if (wide) 720 else if (roofPreview) 1280 else 1344
        val dpi = if (wide) 240 else if (roofPreview) 368 else 304
        ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 3).use { reader ->
            val display = checkNotNull(displays.createVirtualDisplay(
                "PrioCar film", width, height, dpi, reader.surface, flags
            ))
            var window: Presentation? = null
            var renderer: NativeRoad? = null
            try {
                instrumentation.runOnMainSync {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    val road = NativeRoad(presentation.context, events, night)
                    renderer = road
                    road.avatar.frameTimeMillis = 0L
                    child<MapView>(road).getMapAsync { map = it }
                    child<MapView>(road).addOnDidFinishRenderingFrameListener(
                        MapView.OnDidFinishRenderingFrameListener { _, _, _ -> mapFrame.set(now()) }
                    )
                    presentation.setContentView(road.view)
                    presentation.show()
                    road.start()
                    road.resume()
                    road.render(if (preview) zoomShot(id, 0) else scene(id, 0L, first = true))
                }
                val from = args.getString("from")?.toIntOrNull()?.coerceIn(0, 815) ?: 0
                val step = args.getString("step")?.toIntOrNull()?.coerceIn(1, 60) ?: 1
                take(checkNotNull(renderer), Frames(reader), dir, id, wait,
                    if (preview) 0 else from, if (preview) 1 else step)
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
