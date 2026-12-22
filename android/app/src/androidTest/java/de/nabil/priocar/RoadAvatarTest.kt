package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PointF
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RoadAvatarTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val packet = mapOf(
        "camera" to listOf(53.55, 10.0, 17.0, 99.0, 50.0, true, false),
        "pins" to listOf(listOf("car", 53.55, 10.0, "car", 5, 99.0)),
        "avatar" to "rs6", "focus" to true, "focusTop" to 88, "focusBottom" to 14.5
    )

    @Test fun deltaFramesRetainSelectionButOnlyPhonesCanOrbit() {
        val phone = RoadFrames()
        val projection = RoadFrames()
        val initial = phone.decode(packet)
        val car = projection.decode(packet, retainCamera = true)
        assertTrue(initial.focus)
        assertFalse(car.focus)
        assertEquals("rs6", car.avatar)
        assertEquals(initial.pins, car.pins)
        val delta = phone.decode(mapOf("focusTop" to 0.0))
        assertTrue(delta.focus)
        assertNull(delta.camera)
        assertSame(initial.pins, delta.pins)
        assertEquals("rs6", delta.avatar)
        assertEquals(0f, delta.focusTop, 0f)
        assertEquals(14.5f, delta.focusBottom, 0f)
        assertFalse(phone.decode(mapOf("focus" to false)).focus)
        val stillDriving = projection.decode(emptyMap<String, Any>(), retainCamera = true)
        assertFalse(stillDriving.focus)
        assertSame(car.camera, stillDriving.camera)
        assertEquals("rs6", stillDriving.avatar)
        assertEquals("arrow", RoadFrames().decode(emptyMap<String, Any>()).avatar)
    }

    @Test fun zoomAcrossNorthAndAntimeridianTakesTheShortArc() {
        val before = MapAim(RoadPoint(53.5, 179.99), 17.0, 358.0, 50.0, 300.0, 0.0)
        val after = MapAim(RoadPoint(53.6, -179.99), 21.0, 2.0, 60.0, 100.0, 50.0)
        val mid = before.towards(after, .5)
        assertEquals(53.55, mid.point.lat, .00001)
        assertEquals(180.0, kotlin.math.abs(mid.point.lon), .00001)
        assertEquals(0.0, mid.bearing % 360, .00001)
        assertEquals(19.0, mid.zoom, .001)
        assertEquals(55.0, mid.tilt, .001)
        assertEquals(200.0, mid.top, .001)
        assertEquals(25.0, mid.bottom, .001)
        assertEquals(after, before.towards(after, 1.0))
    }

    @Test fun focusSignalUpdatesAllLensesAndDropsOldGreenImmediately() {
        instrumentation.runOnMainSync {
            val lamp = FocusSignal(instrumentation.targetContext)
            lamp.layoutParams = FrameLayout.LayoutParams(108, 192)
            lamp.layout(0, 0, 108, 192)
            val bitmap = Bitmap.createBitmap(108, 192, Bitmap.Config.ARGB_8888)
            val phases = mapOf("red" to 1, "prepare" to 3, "amber" to 2, "green" to 4, "unknown" to 0)
            for ((phase, mask) in phases) {
                lamp.display(phase, 230f, 170f, 96f)
                bitmap.eraseColor(Color.TRANSPARENT)
                lamp.draw(Canvas(bitmap))
                assertEquals(230f, lamp.x + lamp.width / 2f, .01f)
                assertEquals(170f, lamp.y + lamp.height / 2f, .01f)
                assertEquals(.5f, lamp.scaleY, 0f)
                for (i in 0..2) {
                    val pixel = bitmap.getPixel(49, 40 + i * 54)
                    val bright = Color.red(pixel) > 180 || Color.green(pixel) > 180
                    assertEquals(phase, mask and (1 shl i) != 0, bright)
                }
            }
        }
    }

    @Test fun consumedDismissalCannotBecomeALongPressAndNextGestureStillWorks() {
        instrumentation.runOnMainSync {
            var choices = 0
            var dismiss = true
            val host = RoadTouch(instrumentation.targetContext) { _, _ -> choices++ }
            host.closeFocus = { dismiss }
            fun send(action: Int, elapsed: Long) {
                val e = MotionEvent.obtain(100L, 100L + elapsed, action, 32f, 44f, 0)
                try { host.dispatchTouchEvent(e) } finally { e.recycle() }
            }
            val hold = ViewConfiguration.getLongPressTimeout() + 100L
            send(MotionEvent.ACTION_DOWN, 0)
            dismiss = false
            send(MotionEvent.ACTION_UP, hold)
            assertEquals(0, choices)
            send(MotionEvent.ACTION_DOWN, 0)
            send(MotionEvent.ACTION_UP, hold)
            assertEquals(1, choices)
        }
    }

    @Test fun arrowAndMissingDriverNeverAllocateATextureOrMoveTheCamera() {
        instrumentation.runOnMainSync {
            val host = RoadTouch(instrumentation.targetContext) { _, _ -> fail() }
            host.layout(0, 0, 480, 800)
            val events = object : RoadEvents {
                override fun gesture() = fail()
                override fun choose(lat: Double, lon: Double) = fail()
                override fun failure() = fail()
                override fun loaded() = fail()
            }
            val controller = RoadAvatar(host, events, { null }, { fail() }, { fail() }, { fail() })
            val scene = RoadFrames().decode(packet)
            controller.resume()
            for (frame in listOf(scene.copy(avatar = "arrow"), scene.copy(avatar = "bad-id"),
                scene.copy(pins = emptyList()))) {
                controller.accept(frame)
                assertFalse(controller.selected)
                controller.place(PointF(240f, 400f), 0.0, 50.0, false)
                assertEquals(0, host.childCount)
            }
            controller.pause()
            controller.dispose()
            assertNull(host.closeFocus)
        }
    }
}
