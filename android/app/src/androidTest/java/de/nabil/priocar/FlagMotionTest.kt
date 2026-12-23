package de.nabil.priocar

import android.app.Presentation
import android.graphics.Bitmap
import android.graphics.PixelFormat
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
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.style.sources.VectorSource
import java.io.File
import java.nio.ByteBuffer
import java.util.Locale
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log2
import kotlin.math.sin
import kotlin.math.tan

/**
 * -e flags true on a networked emulator. Optional -e flagSite hamburg|harburg|both
 * and -e flagLight day|night|both. Stills go to cache/flag-motion. Add -e flagFilm true
 * for five seconds of actual display frames per daytime close-up (night if night-only).
 * JPEG by default, -e flagFormat png for lossless. In each sequence directory run
 * ffmpeg -safe 0 -f concat -i frames.ffconcat -vf fps=60 -t 5 -pix_fmt yuv420p shot.mp4
 */
@RunWith(AndroidJUnit4::class)
class FlagMotionTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val folder = File(app.cacheDir, "flag-motion")
    private val failed = AtomicBoolean()
    private val draws = AtomicLong()
    private lateinit var reader: ImageReader
    private lateinit var road: NativeRoad
    private lateinit var map: MapLibreMap
    private val events = object : RoadEvents {
        override fun gesture() = Unit
        override fun choose(lat: Double, lon: Double) = Unit
        override fun failure() { failed.set(true) }
        override fun loaded() = Unit
    }

    private fun <T> main(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return checkNotNull(result).getOrThrow()
    }

    private data class Site(val id: String, val lat: Double, val lon: Double, val bearing: Double,
                            val top: Double, val width: Double, val wideHeight: Double,
                            val wideRight: Double, val wideScale: Double) {
        fun camera(close: Boolean, density: Float): RoadCamera {
            // Aim through a point at height z on the tower, accounting for the difference
            // between scale at the flag and at MapLibre's ground-level camera target.
            val pitch = Math.toRadians(56.0)
            val a = Math.toRadians(bearing)
            val z = if (close) top - 1.12 * width else wideHeight
            val forward = z * tan(pitch)
            val right = if (close) width * .44 else wideRight
            val north = forward * cos(a) - right * sin(a)
            val east = forward * sin(a) + right * cos(a)
            val latitudeScale = cos(Math.toRadians(lat))
            val center = RoadPoint(lat + north / 111319.49, lon + east / (111319.49 * latitudeScale))
            val scale = if (close) width / 220 else wideScale
            val ground = scale + z / (1.5 * 900 * cos(pitch))
            val zoom = log2(156543.03393 * latitudeScale / (ground * density))
            return RoadCamera(center, zoom, bearing, 56.0, false, false)
        }
    }

    private fun at(camera: RoadCamera): Boolean {
        if (!::map.isInitialized) return false
        val current = map.cameraPosition
        val target = current.target ?: return false
        return abs(current.zoom + 1 - camera.zoom) < .02 && abs(current.tilt - camera.tilt) < .2 &&
            abs((current.bearing - camera.bearing + 540) % 360 - 180) < .2 &&
            abs(target.latitude - camera.target.lat) < .00002 &&
            abs(target.longitude - camera.target.lon) < .00002
    }

    private fun show(id: String, camera: RoadCamera, night: Boolean) {
        main {
            road.appearance(night)
            road.render(RoadFrame(camera, emptyList(), emptyList(), buildings3d = true))
        }
        val end = SystemClock.uptimeMillis() + 35000
        while (SystemClock.uptimeMillis() < end) {
            reader.acquireLatestImage()?.close()
            check(!failed.get()) { "MapLibre failed at $id" }
            val ready = main {
                if (!at(camera)) return@main false
                val style = map.style ?: return@main false
                if (!style.isFullyLoaded || style.getLayer(CityLandmarks.ID)?.visibility?.value != "visible")
                    return@main false
                val source = style.getSourceAs<VectorSource>("streets") ?: return@main false
                source.querySourceFeatures(arrayOf("building"), null).isNotEmpty()
            }
            if (ready) {
                // Wait out tile fades and discard old compositions. Do not request
                // repaints, even for stills. Only NativeRoad should drive the animation.
                repeat(12) {
                    SystemClock.sleep(100)
                    reader.acquireLatestImage()?.close()
                }
                return
            }
            SystemClock.sleep(100)
        }
        error("Timed out loading $id at $camera")
    }

    private val packed by lazy { ByteBuffer.allocateDirect(reader.width * reader.height * 4) }

    private fun copy(image: Image, bitmap: Bitmap) {
        val plane = image.planes.first()
        check(plane.pixelStride == 4)
        val src = plane.buffer
        if (plane.rowStride == image.width * 4) {
            bitmap.copyPixelsFromBuffer(src)
        } else {
            val base = src.position()
            packed.clear()
            repeat(image.height) { y ->
                val start = base + y * plane.rowStride
                src.limit(start + image.width * 4).position(start)
                packed.put(src)
            }
            packed.flip()
            bitmap.copyPixelsFromBuffer(packed)
        }
    }

    private fun save(bitmap: Bitmap, file: File) {
        val format = if (file.extension == "png") Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
        file.outputStream().buffered().use { check(bitmap.compress(format, 97, it)) }
    }

    // Only the flag's saturated hoist and lower stripe should move in this crop.
    // Brightness changes alone (e.g. at night) do not count as a moving silhouette.
    private class Motion {
        private val pixels = IntArray(420 * 310)
        private val first = ByteArray(pixels.size)
        var samples = 0
        var maxChanged = 0
        var maxRed = 0
        var maxGreen = 0

        fun measure(bitmap: Bitmap) {
            bitmap.getPixels(pixels, 0, 420, 510, 120, 420, 310)
            var red = 0
            var green = 0
            var changed = 0
            for (i in pixels.indices) {
                val p = pixels[i]
                val r = p ushr 16 and 255
                val g = p ushr 8 and 255
                val b = p and 255
                val color = when {
                    r > 100 && r > 2 * g && 10 * r > 16 * b -> 1
                    g > 60 && 10 * g > 13 * b && g > 2 * r -> 2
                    else -> 0
                }
                if (color == 1) red++
                if (color == 2) green++
                if (samples == 0) first[i] = color.toByte()
                else if (first[i].toInt() != color) changed++
            }
            maxRed = maxOf(maxRed, red)
            maxGreen = maxOf(maxGreen, green)
            if (red >= 200 && green >= 200) {
                samples++
                maxChanged = maxOf(maxChanged, changed)
            }
        }
    }

    private data class Shot(val name: String, val elapsed: Long, val surface: Long, val received: Long)

    private fun manifest(dir: File, shots: List<Shot>) {
        File(dir, "frames.csv").printWriter().use { out ->
            out.println("file,elapsed_ns,surface_ns,received_ns")
            shots.forEach { out.println("${it.name},${it.elapsed},${it.surface},${it.received}") }
        }
        File(dir, "frames.ffconcat").printWriter().use { out ->
            out.println("ffconcat version 1.0")
            for ((i, shot) in shots.withIndex()) {
                val end = shots.getOrNull(i + 1)?.elapsed ?: 5_000_000_000L
                out.println("file '${shot.name}'")
                out.println("option framerate 1000")
                out.printf(Locale.US, "duration %.9f%n", (end - shot.elapsed) / 1e9)
            }
            out.println("file '${shots.last().name}'")
            out.println("option framerate 1000")
        }
    }

    private fun capture(id: String, camera: RoadCamera, close: Boolean, film: Boolean, ext: String) {
        val dir = File(folder, id)
        if (film) {
            check(dir.deleteRecursively() && dir.mkdirs())
        }
        val duration = if (film) 5_000_000_000L else if (close) 1_750_000_000L else 0L
        val before = draws.get()
        val motion = Motion()
        val shots = ArrayList<Shot>()
        val jobs = ArrayList<Future<*>>()
        // Buffer at most four frames. Skip late frames instead of backing up
        // the display, and preserve the real presentation times in the manifest.
        val pool = ArrayBlockingQueue<Bitmap>(if (film) 4 else 1)
        repeat(pool.remainingCapacity()) {
            pool.add(Bitmap.createBitmap(reader.width, reader.height, Bitmap.Config.ARGB_8888))
        }
        val encoders = Executors.newFixedThreadPool(2)
        var nextSample = 0L
        var still: Bitmap? = null
        val timeout = System.nanoTime() + duration + 5_000_000_000L
        try {
            while (System.nanoTime() < timeout) {
                val image = reader.acquireLatestImage()
                if (image == null) {
                    SystemClock.sleep(3)
                    continue
                }
                val received = System.nanoTime()
                val surface = image.timestamp
                val first = shots.firstOrNull()
                val elapsed = when {
                    first == null -> 0L
                    surface > 0 && first.surface > 0 -> surface - first.surface
                    else -> received - first.received
                }
                if (first != null && elapsed >= duration) {
                    image.close()
                    break
                }
                val bitmap = image.use { frame ->
                    if (elapsed <= (shots.lastOrNull()?.elapsed ?: -1L)) null
                    else pool.poll()?.also { copy(frame, it) }
                } ?: continue
                if (first == null) still = bitmap.copy(Bitmap.Config.ARGB_8888, false)
                if (close && elapsed >= nextSample) {
                    motion.measure(bitmap)
                    nextSample = elapsed + 100_000_000L
                }
                val name = shots.size.toString().padStart(4, '0') + ".$ext"
                shots.add(Shot(name, elapsed, surface, received))
                if (film) {
                    jobs.add(encoders.submit {
                        try { save(bitmap, File(dir, name)) } finally { pool.add(bitmap) }
                    })
                } else pool.add(bitmap)
                if (!close) break
            }
            val frames = draws.get() - before
            val message = "$id images=${shots.size} draws=$frames samples=${motion.samples} " +
                "red=${motion.maxRed} green=${motion.maxGreen} changed=${motion.maxChanged}"
            Log.i("PrioFlags", message)
            check(shots.isNotEmpty()) { "No unprompted frame for $id" }
            check(main { at(camera) } && !failed.get()) { "Moved or failed during $id" }
            save(checkNotNull(still), File(folder, "$id.png"))
            jobs.forEach { it.get() }
            if (film) manifest(dir, shots)
            if (close) {
                check(frames >= 3 && motion.samples >= 3 && motion.maxChanged >= 80 &&
                    shots.last().elapsed >= duration - 500_000_000L) { message }
            }
        } finally {
            encoders.shutdown()
            if (encoders.awaitTermination(30, TimeUnit.SECONDS)) pool.forEach { it.recycle() }
            still?.recycle()
        }
    }

    private fun checkIdle(night: Boolean) {
        show("Elbphilharmonie", RoadCamera(RoadPoint(53.54186, 9.98472),
            18.0, 29.0, 56.0, false, false), night)
        val end = SystemClock.uptimeMillis() + 10000
        var last = draws.get()
        var since = SystemClock.uptimeMillis()
        while (SystemClock.uptimeMillis() < end) {
            SystemClock.sleep(100)
            reader.acquireLatestImage()?.close()
            val now = draws.get()
            if (now != last) {
                last = now
                since = SystemClock.uptimeMillis()
            } else if (SystemClock.uptimeMillis() - since >= 800) return
        }
        error("Continuous map redraws after both flags have left the viewport")
    }

    @Test fun flagsMoveAtRestAndLeaveOtherLandmarksIdle() {
        val args = InstrumentationRegistry.getArguments()
        assumeTrue(args.getString("flags") == "true")
        val film = args.getString("flagFilm") == "true"
        val ext = args.getString("flagFormat", "jpg")
        check(ext == "jpg" || ext == "png")
        val site = args.getString("flagSite", "both")
        val light = args.getString("flagLight", "both")
        check(light in listOf("day", "night", "both"))
        val sites = listOf(
            Site("hamburg", 53.55052478, 9.99259837, 207.0, 111.78, 10.6, 56.0, 5.0, .160),
            Site("harburg", 53.45961729, 9.97981081, 304.0, 30.26, 8.0, 13.0, -14.0, .070)
        ).filter { site == "both" || site == it.id }
        check(sites.isNotEmpty())
        check(folder.isDirectory || folder.mkdirs())
        val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        reader = ImageReader.newInstance(1440, 900, PixelFormat.RGBA_8888, 3)
        reader.use {
            val display = checkNotNull(manager.createVirtualDisplay(
                "PrioCar flags", reader.width, reader.height, 230, reader.surface, flags))
            var window: Presentation? = null
            try {
                val density = main {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    road = NativeRoad(presentation.context, events, false)
                    val host = road.view as ViewGroup
                    val surface = (0 until host.childCount).map(host::getChildAt).filterIsInstance<MapView>().single()
                    surface.addOnDidFinishRenderingFrameListener(
                        MapView.OnDidFinishRenderingFrameListener { _, _, _ -> draws.incrementAndGet() }
                    )
                    surface.getMapAsync { map = it }
                    presentation.setContentView(host)
                    presentation.show()
                    road.start()
                    road.resume()
                    host.resources.displayMetrics.density
                }
                for (theme in listOf("day", "night")) {
                    if (light != "both" && theme != light) continue
                    val night = theme == "night"
                    for (place in sites) for (close in listOf(false, true)) {
                        val id = "${place.id}-$theme" + if (close) "-close" else ""
                        val camera = place.camera(close, density)
                        show(id, camera, night)
                        capture(id, camera, close, film && close && (!night || light == "night"), ext)
                    }
                }
                checkIdle(light != "day")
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
