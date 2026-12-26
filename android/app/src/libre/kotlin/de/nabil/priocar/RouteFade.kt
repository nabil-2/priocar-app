package de.nabil.priocar

import kotlin.math.*

/** Only the painted copy of the active guidance line is shortened. The
 * original indices stay intact for directions, traffic and further fixes. */
internal class RouteFade private constructor(
    val ramp: List<RoadPoint>,
    val solid: List<RoadPoint>,
    val colours: List<Pair<Double, Int?>>,
    val span: Double,
    val cut: Double,
    val length: Double
) {
    companion object {
        const val RADIUS = 6371008.8
        private const val MIN_STEP = 1e-5

        /** The pin is a projected navigation position. Never snap an
         * off-route fix or a later visit to the same street to this point. */
        fun create(path: List<RoadPoint>, pin: RoadPoint?, front: Double?,
                   traffic: RouteTraffic?, advance: Double = .0, reserve: Double = advance): RouteFade? {
            if (front == null || !front.isFinite() || front <= 0.0 ||
                path.size < 2 || pin == null) return null
            val first = when {
                path[0] == pin -> 0
                path.size > 2 && path[1] == pin -> 1
                RouteTraffic.arc(path[0], pin) * RADIUS <= .25 -> 0
                else -> return null
            }
            // Keep the entire first section in one source throughout an
            // orbit. Changing a GeoJSON source on every camera frame would
            // briefly remove the leading tiles during a zoom. Only adjust
            // colour stops when the projected length changes.
            val cut = advance + front + .12
            val length = max(3.9, front * 1.45)
            var limit = 40.0
            while (limit < reserve + front + .12 + length + max(2.4, front * .65)) limit *= 2
            val ramp = arrayListOf(path[first])
            val count = path.size - first
            var at = 0.0
            var solid = emptyList<RoadPoint>()
            for (i in first + 1 until path.size) {
                val a = path[i - 1]
                val b = path[i]
                val metres = RouteTraffic.arc(a, b) * RADIUS
                if (metres <= MIN_STEP) continue
                val end = at + metres
                fun between(target: Double): RoadPoint {
                    val u = ((target - at) / metres).coerceIn(0.0, 1.0)
                    if (u == 0.0) return a
                    if (u == 1.0) return b
                    return RoadPoint(a.lat + u * (b.lat - a.lat),
                        wrapDegrees(a.lon + u * wrapDegrees(b.lon - a.lon)))
                }
                if (end >= limit) {
                    val join = between(limit)
                    ramp.add(join)
                    solid = if (end - limit <= MIN_STEP) path.subList(i, path.size)
                        else RouteTail(join, if (i == 1 && path.size > 2) path.routeRest()
                            else path.subList(i, path.size))
                    at = limit
                    break
                }
                ramp.add(b)
                at = end
            }
            val span = at
            val changes = traffic?.changes(count, path[first], path[first + 1],
                0.0, span / RADIUS).orEmpty().map { it.first * RADIUS to it.second }
            return RouteFade(ramp, solid, changes, span, cut, length)
        }
    }

    fun opacity(metres: Double): Double {
        val x = ((metres - cut) / length).coerceIn(0.0, 1.0)
        return x * x * (3 - 2 * x)
    }
}

/** A follow animation covers up to 90 m per GPS fix. Rewind only along
 * this occurrence of the route, never onto another visit to the same road.
 * Both the short line and its traffic indices then stay fixed as the car
 * catches up. The full route is shared, so the cost is local to the fix. */
internal class RouteLead private constructor(
    val path: List<RoadPoint>,
    val before: Double,
    private val from: RoadPoint,
    private val to: RoadPoint
) {
    companion object {
        private fun distance(a: RoadPoint, b: RoadPoint) = RouteTraffic.arc(a, b) * RouteFade.RADIUS

        fun from(tail: RouteTail, position: RoadPoint): RouteLead? {
            val original = tail.original ?: return null
            val target = tail.first()
            val lag = distance(position, target)
            if (lag !in .015..92.0) return null
            val scale = RouteFade.RADIUS * PI / 180
            val east = scale * cos(Math.toRadians(position.lat))
            val start = original.size - tail.size
            var end = target
            var along = .0
            var best = Double.POSITIVE_INFINITY
            var lead: RouteLead? = null
            // Locate the previous screen position once at the beginning
            // of a follow movement. Walk back along the actual road, as
            // two nearby fixes can still span a right-angle bend.
            for (i in start downTo max(0, start - 159)) {
                if (along > 2 * lag + 12 || best < .003) break
                val p = original[i]
                val length = distance(end, p)
                if (length > 1e-5) {
                    val dx = wrapDegrees(p.lon - end.lon) * east
                    val dy = (p.lat - end.lat) * scale
                    val x = wrapDegrees(position.lon - end.lon) * east
                    val y = (position.lat - end.lat) * scale
                    val u = ((x * dx + y * dy) / (dx * dx + dy * dy)).coerceIn(.0, 1.0)
                    val error = hypot(x - dx * u, y - dy * u)
                    if (error < best) {
                        val anchor = RoadPoint(end.lat + (p.lat - end.lat) * u,
                            wrapDegrees(end.lon + wrapDegrees(p.lon - end.lon) * u))
                        lead = RouteLead(RouteTail(anchor, original.subList(i + 1, original.size), original),
                            along + u * length, position, target)
                        best = error
                    }
                    along += length
                }
                end = p
            }
            return lead
        }
    }

    /** MapAim.towards interpolates both geographic ordinates linearly on
     * follow steps. Use that same fraction over the road arc. Independent
     * closest-segment choices would jump across a corner halfway through. */
    fun progress(position: RoadPoint?): Double {
        if (position == null || position == to) return before
        val x = wrapDegrees(to.lon - from.lon)
        val y = to.lat - from.lat
        val t = if (abs(x) > abs(y)) wrapDegrees(position.lon - from.lon) / x
            else (position.lat - from.lat) / y
        return before * t.coerceIn(.0, 1.0)
    }
}

/** Equal-length tails of an immutable original end at the same vertex.
 * Preserve the same list object across fixes to avoid traversing (or
 * uploading) tens of thousands of unchanged vertices on every update. */
internal class RouteSuffix {
    private var original: List<RoadPoint>? = null
    private var rest = emptyList<RoadPoint>()

    fun afterFirst(path: List<RoadPoint>, visible: List<RoadPoint>): List<RoadPoint> {
        val base = (path as? RouteTail)?.original ?: path
        val n = if (visible.size > 2) visible.size - 1 else 0
        if (base !== original || n != rest.size) {
            original = base
            rest = visible.routeRest()
        }
        return rest
    }
}
