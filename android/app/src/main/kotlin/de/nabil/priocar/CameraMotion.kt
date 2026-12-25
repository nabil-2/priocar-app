package de.nabil.priocar

import android.animation.ValueAnimator
import android.os.SystemClock
import android.view.View
import android.view.animation.LinearInterpolator
import kotlin.math.*

/**
 * Follow the shortest world copy in Mercator space. Interpolating on a
 * semicircle in (map distance, visible world width) lets us back out just
 * far enough to see the journey, then approach the destination. A change of
 * zoom in place reduces to linear interpolation in zoom levels.
 */
internal class CameraPath(val start: MapAim, val end: MapAim, extentDp: Double) {
    private fun y(lat: Double) = asinh(tan(Math.toRadians(lat.coerceIn(-85.05112878, 85.05112878))))
    private val y0 = y(start.point.lat)
    private val dy = y(end.point.lat) - y0
    private val dx = wrapDegrees(end.point.lon - start.point.lon)
    private val distance = hypot(dx / 360.0, dy / (2 * PI))
    private val span = extentDp.coerceAtLeast(96.0) * .64 / 256.0
    private val a = span * 2.0.pow(-start.zoom)
    private val b = span * 2.0.pow(-end.zoom)
    // asinh avoids the loss of precision of acosh(1 + epsilon) on short moves.
    private val length = 2 * asinh(hypot(distance, a - b) / (2 * sqrt(a * b)))
    private val turn = abs(wrapDegrees(end.bearing - start.bearing))
    private val pitch = abs(end.tilt - start.tilt)
    val durationMs = (360 + 111 * length + 1.25 * turn + 1.6 * pitch)
        .roundToLong().coerceIn(360L, 1650L)

    // Successive fixes should stay at street scale even when zoomed right in.
    // Large discontinuities, such as a new location after signal loss, are
    // real camera transfers even when both frames point at the car.
    val metres = distance * 40075017.0 * cos(Math.toRadians(start.point.lat))
    val smallStep = metres < 90 && turn < 35 && pitch < 10 && abs(end.zoom - start.zoom) < .7 &&
        abs(start.top - end.top) < 1 && abs(start.left - end.left) < 1 &&
        abs(start.bottom - end.bottom) < 1 && abs(start.right - end.right) < 1

    fun at(t: Double): MapAim {
        if (t <= 0.0) return start
        if (t >= 1.0) return end
        val base = start.towards(end, t)
        if (length < 1e-6 || distance < 1e-13) return base
        val left = sinh(length * (1 - t)) / a
        val right = sinh(length * t) / b
        val progress = right / (left + right)
        val width = sinh(length) / (left + right)
        val point = RoadPoint(Math.toDegrees(atan(sinh(y0 + dy * progress))),
            wrapDegrees(start.point.lon + dx * progress))
        // A globe or a long route can start or finish wider than the
        // normal pullback limit. Keep both ends of the flight continuous.
        val floor = minOf(3.0, start.zoom, end.zoom)
        return base.copy(point = point, zoom = log2(span / width).coerceAtLeast(floor))
    }
}

/** Each display observes its own fix cadence. Finish most follow moves a
 * frame or two before the next fix, without extrapolating the GPS point. */
internal class FollowTiming {
    private var previous: Long? = null
    private var interval = 0.0

    fun reset() {
        previous = null
        interval = 0.0
    }

    fun duration(now: Long): Long {
        val gap = previous?.let { now - it }
        // A batch or a layout update is not a new receiver cadence.
        if (gap == null || gap !in 0L..49L) {
            previous = now
            interval = when {
                gap == null || gap < 0 || gap > 1500 -> 0.0
                // Follow immediately when the receiver starts reporting faster.
                interval == 0.0 || gap < interval -> gap.toDouble()
                else -> interval + .35 * (gap - interval)
            }
        }
        if (interval == 0.0) return 220L
        return (interval * .88).roundToLong().coerceIn(48L, 440L)
    }
}

/** One camera writer per map, always starting at the pose actually on screen. */
internal class CameraMotion(
    private val host: View,
    private val apply: (MapAim) -> Unit,
    private val repaint: () -> Unit
) {
    private val cadence = FollowTiming()
    private var animator: ValueAnimator? = null
    private var tour: TourFlight? = null
    @Volatile private var rendered = false
    private var target: MapAim? = null
    val running get() = animator != null || tour != null
    var travelling = false
        private set

    fun cancel() {
        cadence.reset()
        stopAnimator()
    }

    private fun stopAnimator() {
        tour?.let { host.removeCallbacks(it) }
        tour = null
        val old = animator
        animator = null
        target = null
        travelling = false
        old?.cancel()
    }

    fun renderedFrame() { rendered = true }

    // A landmark transfer is independent of the automatic orbit. Advance on
    // presented frames so a covered view, expensive tile or late UI callback
    // cannot consume the entire journey while the user sees the start pose.
    private inner class TourFlight(val path: CameraPath, val arrived: () -> Unit) : Runnable {
        private var last = 0L
        private var elapsed = 0L
        private var requested = 0L

        override fun run() {
            if (tour !== this) return
            val now = SystemClock.uptimeMillis()
            if (!host.isShown || host.windowVisibility != View.VISIBLE) {
                last = 0L
            } else if (last == 0L) {
                last = now
            } else if (rendered) {
                if (elapsed == path.durationMs) {
                    // Wait for the final frame before allowing Flutter to orbit.
                    tour = null
                    target = null
                    travelling = false
                    arrived()
                    return
                }
                elapsed = (elapsed + (now - last).coerceIn(0L, 80L)).coerceAtMost(path.durationMs)
                last = now
                requested = now
                val t = elapsed.toDouble() / path.durationMs
                rendered = false
                apply(path.at(t * t * (3 - 2 * t)))
            } else if (now - requested >= 200L) {
                // MapLibre can coalesce nearly identical poses. Ask for the
                // same pose again without consuming any of the flight.
                requested = now
                repaint()
            }
            if (tour === this) host.postOnAnimation(this)
        }
    }

    fun move(from: MapAim?, to: MapAim, animate: Boolean, tracking: Boolean = false,
             tourArrived: (() -> Unit)? = null) {
        if (from == null || !animate || !ValueAnimator.areAnimatorsEnabled() ||
                (tourArrived == null && !host.isAttachedToWindow)) {
            cancel()
            apply(to)
            tourArrived?.invoke()
            return
        }
        if (target == to && tourArrived == null && tour == null) return
        val extent = (.7 * min(host.width, host.height) + .3 * max(host.width, host.height)) /
            host.resources.displayMetrics.density
        val path = CameraPath(from, to, extent)
        val old = animator
        val continuing = travelling && tracking && target?.let {
            CameraPath(it, to, extent).smallStep
        } == true
        // New fixes during recentering can refine the destination. Preserve the
        // arrival deadline instead of starting another full flight on each fix.
        val remaining = if (continuing && old != null) old.duration - old.currentPlayTime else null
        stopAnimator()
        if (from == to) {
            apply(to)
            tourArrived?.invoke()
            return
        }
        val follow = tracking && !continuing && path.smallStep
        if (!follow) cadence.reset()
        travelling = !follow
        target = to
        if (tourArrived != null) {
            rendered = true
            val flight = TourFlight(path, tourArrived)
            tour = flight
            host.postOnAnimation(flight)
            return
        }
        val next = ValueAnimator.ofFloat(0f, 1f)
        animator = next
        next.duration = when {
            remaining != null -> remaining.coerceAtLeast(160L)
            follow -> cadence.duration(SystemClock.uptimeMillis())
            else -> path.durationMs
        }
        next.interpolator = LinearInterpolator()
        next.addUpdateListener { frame ->
            if (animator !== frame) return@addUpdateListener
            val t = frame.animatedFraction.toDouble()
            val pose = when {
                follow -> from.towards(to, t)
                continuing -> path.at(t * (1 + t * (1 - t)))
                else -> path.at(t * t * (3 - 2 * t))
            }
            if (t >= 1.0) {
                animator = null
                target = null
                travelling = false
            }
            apply(pose)
        }
        next.start()
    }
}
