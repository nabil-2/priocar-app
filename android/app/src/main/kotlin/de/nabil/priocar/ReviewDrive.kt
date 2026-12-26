package de.nabil.priocar

import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * Projection-only cursor for NavigationManagerCallback.onAutoDriveEnabled.
 * One instance per selected route, advanced by the host session every 500 ms.
 * The phone's route cursor, GPS provider and warning services are never touched.
 */
internal class ReviewDrive(
    steps: List<*>? = null, distance: Number? = null, laneSteps: List<*>? = null
) {
    private data class Step(
        val at: Double, val cue: String, val street: String, val type: String, val modifier: String
    )

    private val total = distance.positive()
    private val maneuvers = steps.orEmpty().mapNotNull { item ->
        val row = item as? List<*> ?: return@mapNotNull null
        val at = (row.getOrNull(0) as? Number)?.toDouble() ?: return@mapNotNull null
        if (!at.isFinite() || at < 0) return@mapNotNull null
        fun field(i: Int) = row.getOrNull(i) as? String ?: ""
        Step(at, field(1), field(2), field(3), field(4))
    }.sortedBy { it.at }
    private val lanePoints = laneSteps.orEmpty().mapNotNull { item ->
        val row = item as? List<*> ?: return@mapNotNull null
        val at = (row.getOrNull(0) as? Number).positive() ?: return@mapNotNull null
        val lanes = row.getOrNull(1) as? List<*> ?: return@mapNotNull null
        at to lanes
    }.sortedBy { it.first }

    private var path: List<RoadPoint>? = null
    private var offsets = DoubleArray(0)
    private var destination: RoadPin? = null
    private var initial = emptyMap<Any?, Any?>()
    private var length = 0.0
    private var start = 0.0
    private var duration: Double? = null
    private var travelled = 0.0
    private var segment = 0
    private var stepIndex = 0
    private var laneIndex = 0
    private var street = ""

    private fun begin(road: RoadFrame, nav: Map<*, *>): List<RoadPoint>? {
        // A RoadFrame may already start part-way through the OSRM geometry.
        val points = road.route.toList()
        if (points.size < 2 || points.any { it.lat !in -90.0..90.0 || it.lon !in -180.0..180.0 }) {
            return null
        }
        offsets = DoubleArray(points.size)
        for (i in 1 until points.size) {
            val (east, north) = vector(points[i - 1], points[i])
            offsets[i] = offsets[i - 1] + hypot(east, north)
        }
        val shapeLength = offsets.last()
        if (shapeLength <= 0.01) return null
        val onRoute = nav["offRoute"] != true
        val remaining = (nav["remaining"] as? Number)?.toDouble()
        if (onRoute && remaining != null && remaining <= 0) return null
        length = remaining.takeIf { onRoute }.positive() ?: total ?: shapeLength
        start = ((total ?: length) - length).coerceAtLeast(0.0)
        duration = if (onRoute) (nav["remainingSeconds"] as? Number).positive() else null
        for (i in offsets.indices) offsets[i] = offsets[i] / shapeLength * length
        initial = nav.entries.associate { it.key to it.value }
        street = if (onRoute) nav["street"] as? String ?: "" else ""
        destination = road.pins.firstOrNull { it.id == "goal" && it.icon == "goal" }
            ?: RoadPin("goal", points.last(), "goal", 4, 0.0)
        path = points
        return points
    }

    fun simulate(road: RoadFrame, nav: Map<*, *>): Pair<RoadFrame, Map<*, *>>? {
        val points = path ?: begin(road, nav) ?: return null
        if (travelled >= length) return null
        val first = travelled == 0.0
        // Prefer the provider's average pace, bounded for a legible review.
        val pace = duration?.let { (length / it).coerceIn(5.0, 30.0) } ?: 12.5
        travelled += pace * 0.5
        if (travelled >= length) return null
        while (segment < points.lastIndex - 1 && offsets[segment + 1] <= travelled) segment++

        fun position(at: Double): RoadPoint {
            if (at >= length) return points.last()
            var i = segment
            while (i < points.lastIndex - 1 && offsets[i + 1] <= at) i++
            val t = (at - offsets[i]) / (offsets[i + 1] - offsets[i])
            val a = points[i]
            val b = points[i + 1]
            return RoadPoint(
                a.lat + (b.lat - a.lat) * t,
                wrap(a.lon + wrap(b.lon - a.lon) * t)
            )
        }

        val here = position(travelled)
        val (east, north) = vector(here, position(travelled + 8.0))
        val bearing = (Math.toDegrees(atan2(east, north)) + 360.0) % 360.0
        val camera = RoadCamera(here, 17.2, bearing, 50.0, ahead = true, animate = !first)
        val pins = road.pins.filter { it.savedPlace || it.icon.isStopIcon() } +
            listOfNotNull(destination, RoadPin("car", here, "car", 5, bearing))
        // Capture the segment for this frame so subsequent ticks cannot change it.
        val head = segment
        val remaining = object : AbstractList<RoadPoint>() {
            override val size = points.size - head
            override fun get(index: Int) = if (index == 0) here else points[head + index]
        }
        // The review car advances at the simulated pace. A real stationary
        // vehicle's open doors, brake lights or approach zoom do not apply.
        return road.copy(camera = camera, pins = pins, route = remaining, focus = false,
            routeTraffic = null, routeSource = null, weather = null,
            speedMps = pace, vehicleDoors = 0, vehicleLights = 0, approachingStop = false,
            slowOrbit = false, alternatives = emptyList()) to guidance()
    }

    private fun guidance(): Map<*, *> {
        val along = start + travelled
        val left = length - travelled
        while (stepIndex < maneuvers.size && maneuvers[stepIndex].at <= along + 0.5) {
            street = maneuvers[stepIndex++].street
        }
        var cue = if (left <= 12) "Ziel erreicht" else "Ziel voraus"
        var type = "arrive"
        var modifier = ""
        var turn = left
        for (i in stepIndex until maneuvers.size) {
            val step = maneuvers[i]
            if (step.at - along > left) break
            if (step.cue.isBlank()) continue
            cue = step.cue
            type = step.type
            modifier = step.modifier
            turn = step.at - along
            break
        }
        // A snapshot without a step list still has one known maneuver.
        if (maneuvers.isEmpty() && initial["offRoute"] != true) {
            val first = (initial["turn"] as? Number).positive()
            if (first != null && first > travelled + 0.5 && first < length) {
                cue = initial["cue"] as? String ?: "Geradeaus"
                type = initial["type"] as? String ?: "continue"
                modifier = initial["modifier"] as? String ?: ""
                turn = first - travelled
            }
        }
        while (laneIndex < lanePoints.size && lanePoints[laneIndex].first <= along + 0.5) laneIndex++
        return initial.toMutableMap().apply {
            put("offRoute", false)
            put("remaining", left)
            put("turn", turn)
            put("cue", cue)
            put("street", street)
            put("type", type)
            put("modifier", modifier)
            remove("remainingSeconds")
            remove("turnSeconds")
            remove("detour")
            remove("trafficSource")
            remove("queueLabel")
            remove("roadworkLabel")
            // A review cursor moves independently. Never replay the lanes
            // from the phone's initial GPS fix after leaving that junction.
            remove("lanes")
            remove("laneMeters")
            remove("laneSeconds")
            if (laneIndex < lanePoints.size && (left >= 20 || turn < left)) {
                val (at, lanes) = lanePoints[laneIndex]
                val distance = at - along
                if (distance <= turn && distance <= 400) {
                    put("lanes", lanes)
                    put("laneMeters", distance)
                    duration?.let { put("laneSeconds", it * distance / length) }
                }
            }
            duration?.let {
                put("remainingSeconds", it * left / length)
                put("turnSeconds", it * turn / length)
            }
        }
    }

    private fun Number?.positive() = this?.toDouble()?.takeIf { it.isFinite() && it > 0 }

    private fun wrap(degrees: Double) = when {
        degrees > 180.0 -> degrees - 360.0
        degrees < -180.0 -> degrees + 360.0
        else -> degrees
    }

    private fun vector(a: RoadPoint, b: RoadPoint): Pair<Double, Double> {
        val east = wrap(b.lon - a.lon) * 111320.0 * cos(Math.toRadians((a.lat + b.lat) * .5))
        return east to ((b.lat - a.lat) * 111320.0)
    }
}
