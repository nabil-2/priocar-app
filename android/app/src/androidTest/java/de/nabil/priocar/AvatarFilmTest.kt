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
 *     ffmpeg -framerate 20 -i film/%03d.jpg -pix_fmt yuv420p -movflags +faststart film.mp4
 *
 * day = Spider, night = GT3 RS. Copy each take before the next, which replaces
 * cache/film/000.jpg ... 219.jpg. Optional -e settleMs 450 increases real wait
 * per frame without changing playback speed. Label this as a demo with map
 * attribution on the publishing page. The location is stationary and the
 * phases are scripted. No live signal, GPS, Flutter controls or screen capture.
 */
@RunWith(AndroidJUnit4::class)
class AvatarFilmTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val loaded = AtomicLong()
    private val failed = AtomicBoolean()
    private val mapFrame = AtomicLong()
    private val carFrame = AtomicLong()
    private val here = RoadPoint(53.54753, 9.98738)
    // Hamburg demo lane 2421, stop line on Willy-Brandt-Straße.
    private val stopLine = RoadPoint(53.5473703, 9.9884062)
    private val camera = RoadCamera(here, 17.85, 104.0, 50.0, ahead = true, animate = false)
    private val vehicle = RoadPin("car", here, "car", 5, 104.0)

    private fun scene(id: String, ms: Long, first: Boolean = false): RoadFrame {
        val phase = when {
            ms < 7100 -> "red"
            ms < 8000 -> "prepare"
            else -> "green"
        }
        val lamp = RoadPin("light", stopLine, phase, 3, 0.0)
        return RoadFrame(if (first) camera else null, listOf(lamp, vehicle), emptyList(),
            avatar = id, focus = ms in 600L until 9700L, focusTop = 18f, focusBottom = 18f)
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
            val view = child<AvatarView>(road)
            // Preserve all worker and surface callbacks. Also record when a
            // new texture has actually reached Android's composition pass.
            view.surfaceTextureListener = object : TextureView.SurfaceTextureListener by view {
                override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
                    view.onSurfaceTextureUpdated(surface)
                    carFrame.set(now())
                }
            }
        }
        check(road.avatar.hasPixels) { "No vehicle texture after warm-up" }
    }

    private fun take(road: NativeRoad, frames: Frames, dir: File, id: String, wait: Long, from: Int) {
        warmup(road, frames)
        for (index in 0 until 220) {
            // When resuming a capture, initialise the orbit at its original
            // timestamp before seeking to the saved portion of the timeline.
            if (index < from && index !in 12..13) continue
            val ms = index * 50L
            val previousMap = mapFrame.get()
            val previousCar = carFrame.get()
            val previousImage = frames.count
            instrumentation.runOnMainSync {
                road.avatar.frameTimeMillis = ms
                road.render(scene(id, ms))
            }
            val minimum = now() + wait
            // Stationary bookends and the last sub-tenth-degree change may
            // have no new SurfaceTexture buffer because poses are quantised.
            val moving = ms in 700L..9650L || ms in 9750L..10250L
            var bothReady = 0L
            var repainted = false
            while (true) {
                frames.poll()
                val map = mapFrame.get()
                val car = carFrame.get()
                val time = now()
                if (bothReady == 0L && car > previousCar && map > previousMap) bothReady = time
                if (time >= minimum) {
                    if (!moving) break
                    if (bothReady != 0L && time >= bothReady + 65 && frames.count > previousImage) break
                    // Allow for software GPUs that occasionally miss the first
                    // composition when map zoom changes. Repaint the same pose,
                    // never skip an animation step to catch up with the wall clock.
                    if (time >= minimum + 1800 && frames.count == previousImage && !repainted) {
                        repainted = true
                        instrumentation.runOnMainSync { road.view.invalidate() }
                    }
                    if (time >= minimum + 8000 || (time >= minimum + 2400 && frames.count > previousImage)) {
                        check(frames.count > previousImage) { "Stalled display at frame " + index }
                        Log.w("AvatarFilm", "Renderer did not report both updates at frame " + index)
                        break
                    }
                }
                SystemClock.sleep(17)
            }
            check(!failed.get() && road.avatar.hasPixels) { "Renderer failed at frame " + index }
            if (index >= from) frames.write(dir, index)
            if (index % 20 == 0) Log.i("AvatarFilm", id + " frame " + index + "/220")
        }
    }

    @Test fun capture() {
        val args = InstrumentationRegistry.getArguments()
        val mode = args.getString("film")
        assumeTrue(mode == "day" || mode == "night")
        val night = mode == "night"
        val id = if (night) "gt3rs" else "spider"
        val wait = (args.getString("settleMs")?.toLongOrNull() ?: 390L).coerceIn(300L, 3000L)
        val dir = File(app.cacheDir, "film")
        check(dir.isDirectory || dir.mkdirs())
        val displays = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        ImageReader.newInstance(450, 840, PixelFormat.RGBA_8888, 3).use { reader ->
            val display = checkNotNull(displays.createVirtualDisplay(
                "PrioCar film", 450, 840, 190, reader.surface, flags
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
                    child<MapView>(road).addOnDidFinishRenderingFrameListener(
                        MapView.OnDidFinishRenderingFrameListener { _, _, _ -> mapFrame.set(now()) }
                    )
                    presentation.setContentView(road.view)
                    presentation.show()
                    road.start()
                    road.resume()
                    road.render(scene(id, 0L, first = true))
                }
                val from = args.getString("from")?.toIntOrNull()?.coerceIn(0, 193) ?: 0
                take(checkNotNull(renderer), Frames(reader), dir, id, wait, from)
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
