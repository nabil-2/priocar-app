package de.nabil.priocar

import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import kotlin.math.abs
import kotlin.math.hypot

/** MapLibre reports the same "gesture" for a drag, pinch, tilt and double
 * tap. In particular a pinch around an off-centre focal point *also* moves
 * the map target. Compare the SDK's actual before/after zoom, never that
 * target displacement, to decide whether to leave following. */
internal class RoadGestures(
    private val host: View,
    private val events: RoadEvents,
    private val read: () -> Pose?,
    private val pan: () -> Unit
) {
    data class Pose(val zoom: Double, val bearing: Double, val tilt: Double)

    private val config = ViewConfiguration.get(host.context)
    private val slop = config.scaledTouchSlop.toFloat()
    private var start: Pose? = null
    private var down = false
    private var many = false
    private var dragged = false
    private var transformed = false
    private var quickScale = false
    private var tapTime = -1L
    private var x = 0f
    private var y = 0f
    private var spanX = 0f
    private var spanY = 0f
    private val settle = Runnable { finish() }

    var active = false
        private set

    fun touch(event: MotionEvent) {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                // A new contact may interrupt the end of a double-tap zoom.
                finish()
                down = true
                quickScale = tapTime >= 0 &&
                    event.eventTime - tapTime in 0L..ViewConfiguration.getDoubleTapTimeout().toLong() &&
                    hypot(event.x - x, event.y - y) <= config.scaledDoubleTapSlop
                tapTime = -1
                many = false
                dragged = false
                transformed = false
                start = read()
                x = event.x
                y = event.y
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                many = true
                dragged = false
                if (event.pointerCount != 2) return
                if (!active) start = read()
                begin()
                spanX = event.getX(1) - event.x
                spanY = event.getY(1) - event.y
                x = event.x + spanX / 2
                y = event.y + spanY / 2
            }
            MotionEvent.ACTION_MOVE -> {
                if (!many) {
                    if (hypot(event.x - x, event.y - y) > slop) dragged = true
                } else if (event.pointerCount == 2) {
                    val dx = event.getX(1) - event.x
                    val dy = event.getY(1) - event.y
                    // A change in the vector between fingers indicates
                    // scale/rotation even if the zoom returns to its start.
                    if (hypot(dx - spanX, dy - spanY) > slop) transformed = true
                    if (hypot(event.x + dx / 2 - x, event.y + dy / 2 - y) > slop * 2) dragged = true
                }
                // MapLibre coalesces move-start events during an existing
                // camera ease. Hold new GPS moves even in that case.
                if (dragged || transformed) begin()
            }
            MotionEvent.ACTION_CANCEL -> {
                val held = active
                reset()
                tapTime = -1
                if (held) events.zoom(0.0)
            }
            MotionEvent.ACTION_UP -> {
                down = false
                if (!many && !dragged) tapTime = event.eventTime
                // A swipe or twist is unambiguous on lift. Immediately expose
                // the new mode, even if a compass tap interrupts inertia.
                // A scale alone still needs the SDK's final zoom delta.
                val turned = many && active && start?.let { before ->
                    read()?.let { after -> rotated(before, after) }
                } == true
                if (turned || dragged && !many && !quickScale) finish() else moving()
            }
        }
    }

    fun scroll() {
        if (down || active) return
        start = read()
        dragged = false
        transformed = true
        begin()
    }

    /** Called only for an SDK gesture, never for a programmatic camera move. */
    fun begin() {
        if (active || start == null) return
        active = true
        moving()
    }

    fun moving() {
        if (!active || down) return
        // Some SDK cancellations omit idle. Keep a fallback, renewed during
        // inertia, so a dropped callback cannot permanently freeze tracking.
        host.removeCallbacks(settle)
        host.postDelayed(settle, 300)
    }

    fun idle() {
        if (active && !down) finish()
    }

    private fun rotated(before: Pose, after: Pose) =
        many && abs(wrapDegrees(after.bearing - before.bearing)) > 1.5

    private fun finish() {
        if (!active) return
        val before = start
        val after = read()
        reset()
        if (before == null || after == null) return
        val delta = after.zoom - before.zoom
        val zoomed = delta.isFinite() && abs(delta) >= .01
        val tilted = abs(after.tilt - before.tilt) > .5
        // Preserve the actual camera after a twist. A synthetic zoom(0)
        // here used to reapply north-up and the last GPS target together.
        val scale = zoomed && (many || quickScale || !dragged)
        // A picker has no vehicle to follow. Even a pinch around a fixed
        // focal point shifts its centre. Release the initial seed so that
        // a layout change cannot replay it after the gesture.
        val exploring = events.picking || rotated(before, after) || zoomed && after.zoom < 4.0
        if (exploring || dragged && !scale && !(many && (tilted || transformed))) {
            pan()
            events.gesture()
        } else {
            // Zero still recentres an off-centre pinch at a zoom limit or a
            // gesture that did not actually rotate or pan the camera.
            events.zoom(if (zoomed) delta else 0.0)
        }
    }

    fun reset() {
        host.removeCallbacks(settle)
        active = false
        down = false
        start = null
    }
}
