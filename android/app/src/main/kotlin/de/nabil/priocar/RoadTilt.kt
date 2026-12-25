package de.nabil.priocar

import android.view.MotionEvent
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Decide once, before the SDK gets a chance to treat small differences in
 * finger speed as rotation. Pinches, deliberate twists and horizontal drags
 * stay with the SDK. No synthetic pointer-down or finish is sent to Dart.
 */
internal class RoadTilt(private val host: RoadTouch, slop: Float) {
    private val dp = host.resources.displayMetrics.density
    private val threshold = max(slop, 7f * dp)
    private var start: MapAim? = null
    private var first = -1
    private var second = -1
    private var x1 = 0f
    private var y1 = 0f
    private var x2 = 0f
    private var y2 = 0f
    private var angle = 0.0
    private var locked = false
    private var finished = false

    private fun reset() {
        start = null
        locked = false
        finished = false
    }

    /** Return true if the packet must not reach either SDK gesture detector. */
    fun consume(event: MotionEvent, cancelSdk: () -> Unit): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> reset()
            MotionEvent.ACTION_POINTER_DOWN -> {
                if (locked) {
                    finished = true
                    return true
                }
                if (event.pointerCount != 2) {
                    reset()
                    return false
                }
                start = host.readTiltPose?.invoke() ?: return false
                first = event.getPointerId(0)
                second = event.getPointerId(1)
                x1 = event.getX(0)
                y1 = event.getY(0)
                x2 = event.getX(1)
                y2 = event.getY(1)
            }
            MotionEvent.ACTION_MOVE -> {
                val pose = start ?: return false
                if (finished) return true
                val i = event.findPointerIndex(first)
                val j = event.findPointerIndex(second)
                if (i < 0 || j < 0) return locked
                val dy1 = event.getY(i) - y1
                val dy2 = event.getY(j) - y2
                val dy = (dy1 + dy2) * .5f
                if (!locked) {
                    val dx1 = event.getX(i) - x1
                    val dx2 = event.getX(j) - x2
                    val dx = (dx1 + dx2) * .5f
                    val shear = hypot(dx1 - dx2, dy1 - dy2)
                    // Withhold the first few pixels of motion. Passing them
                    // through would rotate the map before a tilt can lock.
                    if (max(abs(dx), abs(dy)) < threshold && shear < threshold * 1.65f) return true
                    // Classify displacement, independent of the height at
                    // which either finger landed. Wait through a short lag
                    // from the second finger before handing off to the SDK.
                    val both = dy1 * dy2 > 0 && min(abs(dy1), abs(dy2)) >= abs(dy) * .18f
                    if (!both && abs(dy) > abs(dx) && shear < threshold * 2.4f &&
                        min(abs(dy1), abs(dy2)) < threshold * .4f) return true
                    if (!both || abs(dy) < abs(dx) ||
                        shear > max(threshold * 1.7f, abs(dy) * 1.22f)) {
                        reset()
                        return false
                    }
                    locked = true
                    host.gestures?.reset()
                    cancelSdk()
                }
                // A 150 dp sweep covers the full range. Keep a little
                // deadband at the horizon so a return to 2D is unambiguous.
                val value = (pose.tilt - dy / dp * .4).coerceIn(0.0, 60.0)
                angle = if (value <= 2.0) 0.0 else value
                host.previewTilt?.invoke(pose.copy(tilt = angle))
                return true
            }
            MotionEvent.ACTION_POINTER_UP -> {
                if (!locked) reset() else finished = true
            }
            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_UP -> {
                val pose = start
                val owned = locked
                reset()
                if (owned && pose != null) {
                    if (event.actionMasked == MotionEvent.ACTION_CANCEL) host.previewTilt?.invoke(pose)
                    else host.commitTilt?.invoke(angle)
                    return true
                }
            }
        }
        return locked
    }
}
