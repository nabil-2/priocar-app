package de.nabil.priocar

import android.app.Presentation
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.media.Image
import android.media.ImageReader
import android.os.SystemClock
import android.view.Gravity
import android.view.TextureView
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs

/** Runs the packaged meshes, shaders, EGL worker and Android compositor.
 * A private display avoids driving the phone UI or opening a map/network. */
@RunWith(AndroidJUnit4::class)
class AvatarViewTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext
    private val ids = listOf("gt3rs", "spider", "lc70", "g63", "s63", "bodo", "rs3", "rs6", "rs7", "golf6r")

    @Test fun failedMapModelStaysHiddenThroughAnimationUntilAnotherSelection() {
        instrumentation.runOnMainSync {
            val map = VehicleLayer(FrameLayout(app))
            val view = AvatarView(app, map)
            fun select(id: String, angle: Float) = view.pose(id, 144f, 144f, 80f, angle, 40f, false)
            try {
                select("golf6r", 0f)
                assertEquals(View.VISIBLE, view.visibility)
                view.renderFailed("golf6r")
                repeat(30) {
                    view.roll(it.toFloat())
                    select("golf6r", it.toFloat())
                    assertEquals(View.INVISIBLE, view.visibility)
                }
                select("lc70", 0f)
                view.renderFailed("golf6r") // A late error cannot hide the replacement.
                assertEquals(View.VISIBLE, view.visibility)
                select("golf6r", 0f)
                assertEquals(View.VISIBLE, view.visibility)
            } finally {
                view.dispose()
                map.remove()
            }
        }
    }

    @Test fun allPackagedMeshesHaveSensibleDimensionsAndTriangleCounts() {
        assertEquals(ids.toSet(), AvatarMesh.models)
        for (id in ids) {
            val mesh = AvatarMesh.load(app.assets, id)
            val stride = AvatarMesh.STRIDE
            val bytes = mesh.bytes.limit()
            assertEquals(id, 0, bytes % (stride * 3))
            val triangles = bytes / (stride * 3)
            assertTrue(id + " triangles=" + triangles, triangles in 5000..120000)
            assertTrue(id, mesh.widthRadius in .65f..1.6f)
            assertTrue(id, mesh.midHeight in .35f..1.4f)
            assertTrue(id, mesh.lengthRadius in 1.5f..3.5f)
            assertTrue(id, mesh.lengthRadius > mesh.widthRadius)
            // Sample positions and normals from the actual interleaved buffer.
            for (offset in 0 until bytes step (97 * stride)) {
                for (field in 0..5) {
                    assertTrue(id, mesh.bytes.getFloat(offset + field * 4).isFinite())
                }
            }
        }
    }

    @Test fun allRoadWheelsPivotAtTheirOwnHubAndReachTheGround() {
        for (id in ids) {
            val mesh = AvatarMesh.load(app.assets, id)
            assertTrue(id, mesh.front.z < 0 && mesh.rear.z > 0)
            assertTrue(id, mesh.rear.z - mesh.front.z in 2f..4f)
            for (axle in listOf(mesh.front, mesh.rear)) {
                assertTrue(id, axle.radius in 0.25f..0.5f)
                val circumference = 2 * Math.PI * axle.radius
                assertEquals(id, 2 * Math.PI, axle.angle(circumference.toFloat()), 1e-5)
                assertEquals(id, -Math.PI, axle.angle((-circumference * .5).toFloat()), 1e-5)
            }

            val counts = IntArray(4)
            val hubs = BooleanArray(4)
            val ground = BooleanArray(4)
            val bytes = mesh.bytes
            val stride = AvatarMesh.STRIDE
            var triangleMoves = false
            val totalVertices = bytes.limit() / stride
            assertEquals(id, 0, mesh.opaqueVertices % 3)
            assertTrue(id, mesh.opaqueVertices < totalVertices)
            var doors = 0
            var part = 0
            var body = 0
            for (p in 0 until bytes.limit() step stride) {
                val raw = bytes.get(p + 31).toInt() and 255
                val tag = if (raw < 64) raw and 0xf0 else raw
                val panel = if (raw < 64) raw and 15 else 0
                if (p % (stride * 3) == 0) part = panel
                if (part != panel || part > (if (id == "lc70") 6 else 5)) fail("$id split panel triangle")
                if (part != 0) doors = doors or (1 shl (minOf(5, part) - 1))
                val moves = tag == AvatarMesh.HUB || tag == AvatarMesh.WHEEL
                if (p % (stride * 3) == 0) triangleMoves = moves
                if (triangleMoves != moves) fail("$id partially rotating triangle")
                if ((p / stride >= mesh.opaqueVertices) != (tag == AvatarMesh.GLASS))
                    fail("$id panes must form the final draw range")
                if (tag == AvatarMesh.GLASS) continue
                if (tag == AvatarMesh.PAINT) {
                    if (bytes.get(p + 29).toInt() != 0) fail("$id paintable light")
                    body++
                } else if (!moves && tag != 0) fail("$id unexpected vertex label $tag")
                if (!moves) continue
                val x = bytes.getFloat(p)
                val y = bytes.getFloat(p + 4)
                val z = bytes.getFloat(p + 8)
                val corner = (if (z > 0) 2 else 0) + (if (x > 0) 1 else 0)
                val axle = if (z > 0) mesh.rear else mesh.front
                val dy = y - axle.radius
                val dz = z - axle.z
                // A spare, axle beam or rotating piece of bodywork would fail here.
                if (abs(x) < .45f || dy * dy + dz * dz > (axle.radius + .001f) * (axle.radius + .001f)) {
                    fail("$id rotating vertex outside road wheel")
                }
                if (tag == AvatarMesh.HUB) {
                    if (dy != 0f || dz != 0f) fail("$id inconsistent hub centre")
                    hubs[corner] = true
                }
                if (abs(y) < .01f) ground[corner] = true
                counts[corner]++
            }
            assertEquals(id, DoorPose.maskFor(id), doors)
            assertTrue(id, counts.all { it > 1000 })
            assertTrue("$id has no paintable panels", body > 0)
            assertTrue(id, hubs.all { it } && ground.all { it })
        }
    }

    /** Sample strictly *inside* the 192 px texture quad. A black opaque
     * background cannot pass, even if the body and its shadow draw correctly. */
    private class Frame(image: Image) {
        private val colors = IntArray(84 * 84)
        private var backdrop = 0
        private var highlights = 0
        private var blue = 0

        init {
            val plane = image.planes.first()
            val buffer = plane.buffer
            var i = 0
            for (y in 44 until 212 step 2) {
                val row = buffer.position() + y * plane.rowStride
                for (x in 44 until 212 step 2) {
                    val p = row + x * plane.pixelStride
                    val r = buffer.get(p).toInt() and 255
                    val g = buffer.get(p + 1).toInt() and 255
                    val b = buffer.get(p + 2).toInt() and 255
                    colors[i++] = Color.rgb(r, g, b)
                    if (r > 215 && b > 215 && g < 40) {
                        backdrop++
                    } else {
                        if (r + g + b > 210) highlights++
                        if (b > 170 && b - r > 100 && g > 40) blue++
                    }
                }
            }
        }

        val arrow get() = backdrop > colors.size - 600 && blue > 20
        val model get() = backdrop in 900..(colors.size - 700) && highlights > 120

        fun differsFrom(other: Frame): Boolean {
            var changed = 0
            for (i in colors.indices) {
                val a = colors[i]
                val b = other.colors[i]
                val delta = abs(Color.red(a) - Color.red(b)) + abs(Color.green(a) - Color.green(b)) +
                    abs(Color.blue(a) - Color.blue(b))
                if (delta > 60 && ++changed > 100) return true
            }
            return false
        }

        fun hasMoreBlueThan(red: Frame): Boolean {
            var swapped = 0
            for (i in colors.indices) {
                if (Color.blue(colors[i]) > Color.blue(red.colors[i]) + 35 &&
                    Color.red(colors[i]) + 35 < Color.red(red.colors[i]) && ++swapped >= 60) return true
            }
            return false
        }

        override fun toString() = "background=" + backdrop + " highlights=" + highlights + " blue=" + blue
    }

    private fun awaitFrame(reader: ImageReader, label: String, matches: (Frame) -> Boolean): Frame {
        val deadline = SystemClock.elapsedRealtime() + 8000
        var last: Frame? = null
        while (SystemClock.elapsedRealtime() < deadline) {
            reader.acquireLatestImage()?.use { image ->
                val frame = Frame(image)
                if (matches(frame)) return frame
                last = frame
            }
            SystemClock.sleep(24)
        }
        throw AssertionError(label + " missing. Last frame " + last)
    }

    @Test fun workerDrawsTransparentCarsChangesViewAndRestoresTheArrow() {
        val displays = checkNotNull(app.getSystemService(DisplayManager::class.java))
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        val ready = AtomicBoolean()
        val hidden = AtomicInteger()
        ImageReader.newInstance(256, 256, PixelFormat.RGBA_8888, 3).use { reader ->
            val display = checkNotNull(displays.createVirtualDisplay(
                "PrioCar vehicle test", 256, 256, 160, reader.surface, flags
            ))
            var window: Presentation? = null
            var view: AvatarView? = null
            try {
                instrumentation.runOnMainSync {
                    val presentation = Presentation(app, display.display)
                    window = presentation
                    presentation.window?.requestFeature(Window.FEATURE_NO_TITLE)
                    presentation.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                    val content = FrameLayout(presentation.context)
                    content.setBackgroundColor(Color.MAGENTA)
                    val fallback = ImageView(content.context)
                    fallback.setImageBitmap(RoadIcons(content.context).get("car"))
                    content.addView(fallback, FrameLayout.LayoutParams(48, 48, Gravity.CENTER))
                    val avatar = AvatarView(content.context)
                    view = avatar
                    avatar.onReady = { visible ->
                        if (!visible) hidden.incrementAndGet()
                        fallback.visibility = if (visible) View.INVISIBLE else View.VISIBLE
                        ready.set(visible)
                    }
                    content.addView(avatar, FrameLayout.LayoutParams(-1, -1))
                    presentation.setContentView(content)
                    presentation.show()
                }
                val avatar = checkNotNull(view)
                var previous = awaitFrame(reader, "initial fallback") { !ready.get() && it.arrow }
                fun pose(id: String, yaw: Float, night: Boolean = false, restart: Boolean = false) {
                    instrumentation.runOnMainSync {
                        if (restart) avatar.hide()
                        avatar.pose(id, 128f, 128f, 192f, yaw, 56f, night)
                    }
                    previous = awaitFrame(reader, id + " yaw=" + yaw) {
                        ready.get() && it.model && it.differsFrom(previous)
                    }
                }

                pose(ids.first(), 0f)
                pose(ids.first(), 180f)
                // Change only the uniform. No camera movement, model switch,
                // fallback arrow or explicit surface invalidation is required.
                val original = previous
                val interruptions = hidden.get()
                fun finish(rgb: Int) = instrumentation.runOnMainSync {
                    avatar.pose(ids.first(), 128f, 128f, 192f, 180f, 56f, false, vehiclePaint = rgb)
                }
                finish(0xff1910)
                val red = awaitFrame(reader, "red paint") {
                    ready.get() && it.model && it.differsFrom(original)
                }
                finish(0x1045ff)
                val blue = awaitFrame(reader, "blue paint") {
                    ready.get() && it.model && it.hasMoreBlueThan(red)
                }
                finish(0)
                previous = awaitFrame(reader, "factory paint") {
                    ready.get() && it.model && it.differsFrom(blue) && !it.differsFrom(original)
                }
                fun switches(bits: Int) = instrumentation.runOnMainSync {
                    avatar.pose(ids.first(), 128f, 128f, 192f, 180f, 56f, false, vehicleDoors = bits)
                }
                switches(3)
                val open = awaitFrame(reader, "both front doors") {
                    ready.get() && it.model && it.differsFrom(original)
                }
                switches(0)
                previous = awaitFrame(reader, "closing doors") {
                    ready.get() && it.model && it.differsFrom(open) && !it.differsFrom(original)
                }
                // Android Auto can go straight from a small icon to a fixed
                // close-up. The first swap may still have the icon's buffer.
                // With no further poses, observe the full-resolution redraw.
                val updates = AtomicInteger()
                instrumentation.runOnMainSync {
                    val listener = checkNotNull(avatar.surfaceTextureListener)
                    avatar.surfaceTextureListener = object : TextureView.SurfaceTextureListener by listener {
                        override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
                            listener.onSurfaceTextureUpdated(surface)
                            updates.incrementAndGet()
                        }
                    }
                    avatar.pose(ids.first(), 128f, 128f, 348f, 180f, 56f, false)
                }
                try {
                    awaitFrame(reader, "stationary resize") { ready.get() && updates.get() >= 2 }
                } catch (failure: AssertionError) {
                    throw AssertionError("Ready=${ready.get()} updates=${updates.get()}",failure)
                }
                instrumentation.runOnMainSync {
                    avatar.surfaceTextureListener = avatar
                    avatar.pose(ids.first(), 128f, 128f, 192f, 180f, 56f, false)
                }
                previous = awaitFrame(reader, "return to small model") {
                    ready.get() && it.model && !it.differsFrom(original)
                }
                assertEquals(interruptions, hidden.get())
                // A fast A → B → A can overwrite the pending B. The last A
                // still needs to take over from the fallback arrow.
                instrumentation.runOnMainSync {
                    avatar.pose("rs3", 128f, 128f, 192f, 90f, 56f, false)
                    avatar.pose(ids.first(), 128f, 128f, 192f, 42f, 56f, false)
                }
                previous = awaitFrame(reader, "rapid re-selection") {
                    ready.get() && it.model && it.differsFrom(previous)
                }
                for (i in 1 until ids.size) {
                    pose(ids[i], if (i % 2 == 0) 37f else -37f, night = i % 2 != 0)
                }
                // Queue a new pose before the prior EGL worker has closed.
                pose("lc70", 90f, restart = true)
                instrumentation.runOnMainSync { avatar.hide() }
                previous = awaitFrame(reader, "hidden") { !ready.get() && it.arrow }
                pose("rs6", -90f)
                instrumentation.runOnMainSync { avatar.pose("arrow", 128f, 128f, 192f, 0f, 0f, false) }
                awaitFrame(reader, "arrow") { !ready.get() && it.arrow }
            } finally {
                try {
                    instrumentation.runOnMainSync {
                        view?.dispose()
                        window?.dismiss()
                    }
                } finally {
                    display.release()
                }
            }
        }
    }
}
