package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.SystemClock
import android.util.Log
import android.view.TextureView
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
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Optional site footage. Requires the debug app, its instrumentation APK and
 * available Hamburg map tiles. Skip unless explicitly requested via -e film.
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
 * per frame without changing playback speed. Label this as a demo with map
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
    private val mapFrame = AtomicLong()
    private val mapTexture = AtomicLong()
    private val carFrame = AtomicLong()
    private lateinit var map: MapLibreMap
    // Recorded on the eastbound carriageway approaching Kleiner Burstah.
    private val here = RoadPoint(53.547365, 9.988268)
    private val stopLine = RoadPoint(53.5473703, 9.9884062)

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
            vehicleLights = if (!illuminate) 0 else
                16 or (if (ms >= 350L) 8 else 0) or
                (if (ms in 400L until 13300L) 4 else 0) or
                (if (ms in 8800L until 14700L && (ms - 8800L) % 720L < 355L) 1 else 0),
            approachingStop = ms in 400L until 4000L)
    }

    private val events = object : RoadEvents {
        override fun gesture() = Unit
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
        private val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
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

        fun write(dir: File, number: Int) {
            check(count > 0)
            val tmp = File(dir, ".frame")
            tmp.outputStream().buffered().use {
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 97, it))
            }
            check(tmp.renameTo(File(dir, number.toString().padStart(3, '0') + ".jpg")))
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
            observeTexture(child<AvatarView>(road), carFrame)
        }
        check(::map.isInitialized && road.avatar.hasPixels) { "No map or vehicle texture after warm-up" }
    }

    private fun take(road: NativeRoad, frames: Frames, dir: File, id: String, wait: Long, from: Int, step: Int) {
        warmup(road, frames)
        val pick = InstrumentationRegistry.getArguments().getString("pick")?.split(',')
            ?.map { it.trim().toInt().also { n -> require(n in 315..812) } }?.toSet()
        var lastRoad: Int? = null
        for (index in 0 until 960) {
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
            instrumentation.runOnMainSync {
                previousMap = mapTexture.get()
                previousCar = carFrame.get()
                road.avatar.frameTimeNanos = index * 1_000_000_000L / 60L
                road.render(scene(id, ms))
                map.triggerRepaint()
            }
            val minimum = now() + wait
            // Stationary bookends and the last sub-tenth-degree change may
            // have no new SurfaceTexture buffer because poses are quantised.
            val moving = ms in 150L..1930L || ms in 4500L..13583L || ms in 13650L..15850L
            var afterTextures = -1
            var confirmed = false
            while (true) {
                frames.poll()
                val time = now()
                check(time < minimum + 8000) { "Stalled display at frame $index" }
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
            lastRoad = if (index in 314..812) frames.roadSignature() else null
            if (pick?.contains(index) ?: (index >= from && index % step == 0)) frames.write(dir, index)
            if (index % 20 == 0) Log.i("AvatarFilm", id + " frame " + index + "/960")
        }
    }

    @Test fun capture() {
        val args = InstrumentationRegistry.getArguments()
        val mode = args.getString("film")
        assumeTrue(mode == "day" || mode == "night" || mode == "golf" || mode == "lamps")
        illuminate = mode == "lamps"
        val night = mode == "night" || illuminate
        val id = when (mode) {
            "night" -> "gt3rs"
            "golf", "lamps" -> "golf6r"
            else -> "spider"
        }
        val wait = (args.getString("settleMs")?.toLongOrNull() ?: 110L).coerceIn(65L, 3000L)
        val dir = File(app.cacheDir, "film")
        check(dir.isDirectory || dir.mkdirs())
        val displays = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        val wide = args.getString("landscape") == "true"
        val width = if (wide) 1280 else 720
        val height = if (wide) 720 else 1344
        val dpi = if (wide) 240 else 304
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
                    road.render(scene(id, 0L, first = true))
                }
                val from = args.getString("from")?.toIntOrNull()?.coerceIn(0, 815) ?: 0
                val step = args.getString("step")?.toIntOrNull()?.coerceIn(1, 60) ?: 1
                take(checkNotNull(renderer), Frames(reader), dir, id, wait, from, step)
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
