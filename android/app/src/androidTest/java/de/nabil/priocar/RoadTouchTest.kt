package de.nabil.priocar

import android.view.InputDevice
import android.view.MotionEvent
import android.view.ViewConfiguration
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RoadTouchTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private class Input {
        val deltas = mutableListOf<Pair<Float, Float>>()
        val sdk = mutableListOf<Int>()
        var dismissals = 0
        var choices = 0
        var focused = true
        private val context = InstrumentationRegistry.getInstrumentation().targetContext
        val slop = ViewConfiguration.get(context).scaledTouchSlop.toFloat()
        private val view = RoadTouch(context) { _, _ -> choices++ }.apply {
            closeFocus = { focused }
            dragFocus = { dx, dy -> deltas.add(dx to dy) }
            dismissFocus = { dismissals++ }
            setOnTouchListener { _, event ->
                sdk.add(event.actionMasked)
                true
            }
        }

        fun send(action: Int, ms: Long, x: Float = 100f, y: Float = 100f,
                 fingers: Int = 1, id: Int = 0, returnToStart: Boolean = false) {
            val props = Array(fingers) { i -> MotionEvent.PointerProperties().also {
                it.id = id + i
                it.toolType = MotionEvent.TOOL_TYPE_FINGER
            } }
            val coords = Array(fingers) { i -> MotionEvent.PointerCoords().also {
                it.x = x + i * 120f
                it.y = y
                it.pressure = 1f
                it.size = 1f
            } }
            val event = MotionEvent.obtain(100L, 100L + ms, action, fingers, props, coords,
                0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
            try {
                if (returnToStart) event.addBatch(101L + ms, 100f, 100f, 1f, 1f, 0)
                assertTrue(view.dispatchTouchEvent(event))
            } finally {
                event.recycle()
            }
        }
    }

    @Test fun onlyATapDismissesAndTheNextMapGestureStillWorks() {
        instrumentation.runOnMainSync {
            val input = Input()
            val timeout = ViewConfiguration.getLongPressTimeout().toLong()
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_MOVE, 25, 100f + input.slop / 2)
            assertEquals(0, input.dismissals)
            input.send(MotionEvent.ACTION_UP, 55)
            assertEquals(1, input.dismissals)
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_CANCEL, 20)
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_UP, timeout + 1)
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.focused = false
            input.send(MotionEvent.ACTION_UP, 20)
            assertEquals(1, input.dismissals)
            assertTrue(input.deltas.isEmpty())
            assertTrue(input.sdk.isEmpty())
            assertEquals(0, input.choices)
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_UP, timeout + 1)
            assertEquals(listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP), input.sdk)
            assertEquals(1, input.choices)
        }
    }

    @Test fun batchedDragReturningToStartDoesNotDropAPin() {
        instrumentation.runOnMainSync {
            val input = Input()
            input.focused = false
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_MOVE, 25, 100f + 2 * input.slop, returnToStart = true)
            input.send(MotionEvent.ACTION_UP, ViewConfiguration.getLongPressTimeout().toLong() + 1)
            assertEquals(0, input.choices)
        }
    }

    @Test fun dragsTrackPixelsContinuouslyIncludingBatchedMovesAndFinalLift() {
        instrumentation.runOnMainSync {
            val input = Input()
            val step = input.slop + 4f
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_MOVE, 10, 100f + input.slop)
            assertTrue(input.deltas.isEmpty())
            input.send(MotionEvent.ACTION_MOVE, 20, 100f + step, 106f)
            input.send(MotionEvent.ACTION_MOVE, 30, 101f + step, 104f)
            input.send(MotionEvent.ACTION_UP, 40, 100f + step, 104f)
            assertEquals(listOf(step to 6f, 1f to -2f, -1f to 0f), input.deltas)
            input.deltas.clear()
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_MOVE, 15, 100f - step, returnToStart = true)
            input.send(MotionEvent.ACTION_UP, 30)
            assertEquals(listOf(-step to 0f, step to 0f), input.deltas)
            assertEquals(0, input.dismissals)
            assertTrue(input.sdk.isEmpty())
            assertEquals(0, input.choices)
        }
    }

    @Test fun additionalPointersCannotJumpTheCameraOrDismissOnRelease() {
        instrumentation.runOnMainSync {
            val input = Input()
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_POINTER_DOWN or (1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT),
                5, fingers = 2)
            input.send(MotionEvent.ACTION_MOVE, 10, 300f, fingers = 2)
            input.send(MotionEvent.ACTION_POINTER_UP, 15, 300f, fingers = 2)
            input.send(MotionEvent.ACTION_MOVE, 20, 425f, id = 1)
            input.send(MotionEvent.ACTION_UP, 25, 425f, id = 1)
            assertTrue(input.deltas.isEmpty())
            assertEquals(0, input.dismissals)
            assertTrue(input.sdk.isEmpty())
            assertEquals(0, input.choices)
            input.send(MotionEvent.ACTION_DOWN, 0)
            input.send(MotionEvent.ACTION_UP, 30)
            assertEquals(1, input.dismissals)
        }
    }
}
