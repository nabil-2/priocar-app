package de.nabil.priocar

import android.view.InputDevice
import android.view.MotionEvent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Real Android input packets with controllable before/after SDK poses.
 * No location permissions, tile requests, Play services or API key. */
@RunWith(AndroidJUnit4::class)
class RoadGesturesTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private class Input(override val picking: Boolean = false) : RoadEvents {
        val zooms = mutableListOf<Double>()
        var pans = 0
        var releases = 0
        var pose = RoadGestures.Pose(16.0, 0.0, 40.0)
        val host = RoadTouch(InstrumentationRegistry.getInstrumentation().targetContext) { _, _ ->
            fail("Map gestures cannot choose a destination")
        }
        val gestures = RoadGestures(host, this, { pose }) { releases++ }.also { host.gestures = it }
        private var elapsed = 0L
        private var down = 0L

        override fun zoom(delta: Double) { zooms += delta }
        override fun gesture() { pans++ }
        override fun choose(lat: Double, lon: Double) = fail()
        override fun failure() = fail()
        override fun loaded() = Unit

        fun send(action: Int, first: Float, second: Float? = null, vertical: Float = 100f,
                 secondY: Float = vertical) {
            elapsed += 40
            if (action == MotionEvent.ACTION_DOWN) down = elapsed
            val count = if (second == null) 1 else 2
            val properties = Array(count) { i -> MotionEvent.PointerProperties().apply {
                id = i
                toolType = MotionEvent.TOOL_TYPE_FINGER
            } }
            val coords = Array(count) { i -> MotionEvent.PointerCoords().apply {
                x = if (i == 0) first else second!!
                y = if (i == 0) vertical else secondY
                pressure = 1f
                size = 1f
            } }
            val encoded = if (action == MotionEvent.ACTION_POINTER_DOWN ||
                action == MotionEvent.ACTION_POINTER_UP) {
                action or (1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT)
            } else action
            val event = MotionEvent.obtain(down, elapsed, encoded, count, properties, coords,
                0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
            try { host.dispatchTouchEvent(event) } finally { event.recycle() }
        }

        fun pinch() {
            send(MotionEvent.ACTION_DOWN, 100f)
            send(MotionEvent.ACTION_POINTER_DOWN, 100f, 230f)
            gestures.begin()
            send(MotionEvent.ACTION_MOVE, 100f, 420f)
            assertTrue(gestures.active)
        }

        fun lift() {
            send(MotionEvent.ACTION_POINTER_UP, 100f, 420f)
            send(MotionEvent.ACTION_UP, 100f)
        }
    }

    @Test fun offCentrePickerZoomReleasesTheSeedEvenWithoutPanning() {
        instrumentation.runOnMainSync {
            with(Input(picking = true)) {
                pinch()
                pose = pose.copy(zoom = 16.8)
                lift()
                gestures.idle()
                gestures.idle()
                assertEquals(1, releases)
                assertEquals(1, pans)
                assertTrue(zooms.isEmpty())
            }
        }
    }

    @Test fun offCentrePinchUsesActualSdkDeltaOnceAfterInertia() {
        instrumentation.runOnMainSync {
            val input = Input()
            with(input) {
                pinch()
                pose = pose.copy(zoom = 16.8)
                gestures.idle()
                assertTrue(zooms.isEmpty())
                lift()
                pose = pose.copy(zoom = 17.25)
                gestures.moving()
                gestures.idle()
                gestures.idle()
                assertEquals(listOf(1.25), zooms)
                assertFalse(gestures.active)
                assertEquals(0, pans)
                assertEquals(0, releases)
                // A GPS camera animation generates move and idle, no gesture.
                pose = pose.copy(zoom = 16.0)
                gestures.moving()
                gestures.idle()
                assertEquals(1, zooms.size)
                send(MotionEvent.ACTION_DOWN, 100f)
                send(MotionEvent.ACTION_MOVE, 320f)
                send(MotionEvent.ACTION_UP, 320f)
                assertEquals(1, pans)
                assertEquals(1, releases)
            }
        }
    }

    @Test fun doubleTapQuickScaleAndMouseWheelRemainZoomGestures() {
        instrumentation.runOnMainSync {
            with(Input()) {
                repeat(2) {
                    send(MotionEvent.ACTION_DOWN, 100f)
                    send(MotionEvent.ACTION_UP, 100f)
                }
                // A platform view can deliver the SDK start after finger-up.
                gestures.begin()
                pose = pose.copy(zoom = 17.0)
                gestures.idle()
                send(MotionEvent.ACTION_DOWN, 100f)
                send(MotionEvent.ACTION_UP, 100f)
                send(MotionEvent.ACTION_DOWN, 100f)
                send(MotionEvent.ACTION_MOVE, 100f, vertical = 310f)
                send(MotionEvent.ACTION_UP, 100f, vertical = 310f)
                pose = pose.copy(zoom = 16.5)
                gestures.idle()
                gestures.scroll()
                pose = pose.copy(zoom = 17.5)
                gestures.idle()
                assertEquals(listOf(1.0, -.5, 1.0), zooms)
                assertEquals(0, pans)
            }
        }
    }

    @Test fun fingersAtDifferentHeightsCanTiltDespiteUnequalTravel() {
        instrumentation.runOnMainSync {
            with(Input()) {
                var preview = -1.0
                var finished = -1.0
                host.readTiltPose = { MapAim(RoadPoint(53.55, 10.0), 16.0, 25.0, 35.0, 0.0, 0.0) }
                host.previewTilt = { preview = it.tilt }
                host.commitTilt = { finished = it }
                val dp = host.resources.displayMetrics.density
                send(MotionEvent.ACTION_DOWN, 100f, vertical = 240f)
                send(MotionEvent.ACTION_POINTER_DOWN, 100f, 260f, 240f, 340f)
                send(MotionEvent.ACTION_MOVE, 100f, 260f, 240f - 10*dp, 340f)
                send(MotionEvent.ACTION_MOVE, 99f, 258f, 240f - 34*dp, 340f - 12*dp)
                assertEquals(44.2, preview, .1)
                lift()
                assertEquals(preview, finished, .01)
                assertFalse(gestures.active)
                assertTrue(zooms.isEmpty())
                assertEquals(0, pans)
            }
        }
    }

    @Test fun zoomingOutToTheGlobeDoesNotPullTheMapBackToTheDriver() {
        instrumentation.runOnMainSync {
            with(Input()) {
                pinch()
                pose = pose.copy(zoom = 1.0)
                lift()
                gestures.idle()
                assertEquals(1, pans)
                assertTrue(zooms.isEmpty())
            }
        }
    }

    @Test fun manualTwistReleasesFollowInsteadOfSnappingBackNorth() {
        instrumentation.runOnMainSync {
            with(Input()) {
                pinch()
                pose = pose.copy(bearing = 32.0)
                lift()
                // The compass can be tapped before the SDK reports idle.
                assertFalse(gestures.active)
                assertEquals(1, pans)
                pose = pose.copy(bearing = 0.0)
                gestures.idle()
                assertEquals(1, pans)
                assertEquals(1, releases)
                assertTrue(zooms.isEmpty())
            }
        }
    }

    @Test fun zoomLimitTiltAndCancellationNeverBecomePan() {
        instrumentation.runOnMainSync {
            with(Input()) {
                pinch()
                lift()
                gestures.idle()
                send(MotionEvent.ACTION_DOWN, 100f)
                send(MotionEvent.ACTION_POINTER_DOWN, 100f, 230f)
                send(MotionEvent.ACTION_MOVE, 100f, 230f, vertical = 310f)
                pose = pose.copy(tilt = 54.0)
                lift()
                gestures.idle()
                pinch()
                send(MotionEvent.ACTION_CANCEL, 100f)
                gestures.idle()
                assertEquals(listOf(0.0, 0.0, 0.0), zooms)
                assertEquals(0, pans)
                assertFalse(gestures.active)
            }
        }
    }
}
