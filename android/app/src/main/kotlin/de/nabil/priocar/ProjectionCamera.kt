package de.nabil.priocar

import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.atan
import kotlin.math.log2
import kotlin.math.min
import kotlin.math.sinh
import kotlin.math.tan

internal enum class CarMapAction { FULL, REMAINING, FOLLOW }

/** Map state belongs to this display. A zoom changes only the scale, and
 * the next fix still owns the target, heading, tilt and look-ahead. */
internal class ProjectionCamera {
    private var followZoom: Double? = null
    private var overviewZoom: Double? = null
    private var browsing: RoadCamera? = null
    private var view = CarMapAction.FOLLOW
    private var full: List<RoadPoint> = emptyList()
    private var tail: List<RoadPoint> = emptyList()
    private var links: List<List<RoadPoint>> = emptyList()
    val detached get() = browsing != null
    val following get() = browsing == null && view == CarMapAction.FOLLOW
    val overview get() = view != CarMapAction.FOLLOW
    val route get() = if (view == CarMapAction.FULL) full else tail

    val action: CarMapAction get() = when {
        browsing != null || full.size < 2 -> CarMapAction.FOLLOW
        view == CarMapAction.FOLLOW -> CarMapAction.FULL
        view == CarMapAction.FULL && tail.size >= 2 -> CarMapAction.REMAINING
        else -> CarMapAction.FOLLOW
    }

    fun routes(whole: List<RoadPoint>, remaining: List<RoadPoint>,
               access: List<List<RoadPoint>> = emptyList()) {
        full = whole
        tail = remaining
        if (links != access) {
            links = access
            fitted = null
        }
        if (overview && (full.size < 2 || route.size < 2)) recenter(resetZoom = false)
    }

    fun cycle() {
        val next = action
        if (next == CarMapAction.FOLLOW) {
            // Return from an overview to the same 3D zoom as before.
            recenter(resetZoom = !overview && browsing == null)
        } else {
            view = next
            overviewZoom = null
        }
    }

    fun recenter(resetZoom: Boolean) {
        browsing = null
        fitted = null
        view = CarMapAction.FOLLOW
        overviewZoom = null
        if (resetZoom) followZoom = null
    }

    fun zoom(current: RoadCamera, delta: Double) {
        if (!delta.isFinite() || delta == 0.0) return
        val z = (current.zoom + delta).coerceIn(if (overview) 3.0 else 5.0, 24.5)
        when {
            browsing != null -> browsing = current.copy(zoom = z)
            overview -> overviewZoom = z
            else -> followZoom = z
        }
    }

    fun pan(current: RoadCamera, point: RoadPoint) {
        if (point.lat !in -85.05113..85.05113 || point.lon !in -180.0..180.0) return
        browsing = current.copy(target = point, animate = false)
    }

    private var fitted: List<RoadPoint>? = null
    private var width = 0f
    private var height = 0f
    private var fit: RoadCamera? = null

    fun camera(input: RoadCamera, widthDp: Float, heightDp: Float): RoadCamera {
        browsing?.let { return it }
        if (!overview) {
            fitted = null
            return followZoom?.let { input.copy(zoom = it) } ?: input
        }
        // Route tails are immutable snapshots. A signal update on its own
        // does not require scanning all the coordinates of a long route.
        if (fitted !== route || width != widthDp || height != heightDp) {
            fitted = route
            width = widthDp
            height = heightDp
            fit = fitRoute(route, widthDp.toDouble(), heightDp.toDouble())
        }
        val base = fit ?: return input
        return overviewZoom?.let { base.copy(zoom = it) } ?: base
    }

    private fun fitRoute(points: List<RoadPoint>, width: Double, height: Double): RoadCamera? {
        if (points.size < 2 || width <= 0 || height <= 0) return null
        var south = 90.0
        var north = -90.0
        var previous = points.first().lon
        var west = previous
        var east = previous
        // Include both ends of each dotted link in the viewport without
        // adding them to the driven line, route offsets or traffic colours.
        for (point in points.asSequence() + links.asSequence().flatten()) {
            if (point.lat !in -90.0..90.0 || point.lon !in -180.0..180.0) return null
            south = minOf(south, point.lat)
            north = maxOf(north, point.lat)
            // Use the nearest world copy for routes across the antimeridian.
            previous += ((point.lon - previous + 540.0) % 360.0) - 180.0
            west = minOf(west, previous)
            east = maxOf(east, previous)
        }
        fun mercator(lat: Double) = asinh(tan(Math.toRadians(lat.coerceIn(-85.051128, 85.051128))))
        val low = mercator(south)
        val high = mercator(north)
        val center = RoadPoint(Math.toDegrees(atan(sinh((low + high) / 2))),
            ((west + east) / 2 + 540.0) % 360.0 - 180.0)
        // Include the vehicle, its lights and the 48 dp flag, not just
        // the route centreline. Cap padding on narrow split displays.
        val w = width - min(width * .40, 136.0)
        val h = height - min(height * .67, 124.0)
        val world = min(w * 360 / (east - west), h * (2 * PI) / (high - low))
        val zoom = log2(world / 256).coerceIn(3.0, 18.0)
        return RoadCamera(center, zoom, 0.0, 0.0, ahead = false, animate = true)
    }
}

/** Android Auto reports scroll and scale without pointer counts. A pinch can
 * start with a small scroll. Collect the first movement for a few frames so
 * a scale can cancel it. A real drag can start immediately after a pinch. */
internal class ProjectionDrag {
    private var last = 0L
    private var dx = 0f
    private var dy = 0f

    fun add(x: Float, y: Float, now: Long, slop: Float): Boolean {
        if (!x.isFinite() || !y.isFinite() || x == 0f && y == 0f) return false
        if (now - last > 200) clear()
        last = now
        dx += x
        dy += y
        return dx * dx + dy * dy >= slop * slop
    }

    fun clear() { dx = 0f; dy = 0f }

    fun take(): Pair<Float, Float>? {
        if (dx == 0f && dy == 0f) return null
        val step = dx to dy
        clear()
        return step
    }
}
