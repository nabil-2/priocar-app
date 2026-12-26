package de.nabil.priocar

import kotlin.math.*

/** Only keep the last local query (at most 1100 coordinates). At extreme
 * zoom the raw fix can be outside the viewport while a car on the road
 * still occupies most of the display. Reuse geometry, never a past result. */
internal class StreetTrack {
    data class Area(val roads: List<StreetMatch.Street>, val radius: Double)
    private val matcher = StreetMatch()
    private var centre: RoadPoint? = null
    private var area: Area? = null
    private var observation: StreetMatch.Fix? = null
    private var matched: RoadPoint? = null
    var deferred = false
        private set

    fun clear() {
        centre = null
        area = null
        observation = null
        matched = null
        deferred = false
        matcher.clear()
    }

    private fun distance(a: RoadPoint, b: RoadPoint) = 111319.49 * hypot(a.lat-b.lat,
        Math.IEEEremainder(a.lon-b.lon,360.0)*cos(Math.toRadians(a.lat)))

    fun resolve(fix: StreetMatch.Fix, query: () -> Area?): RoadPoint? {
        val old = observation
        val current = if (old?.point == fix.point) fix.copy(time = old.time) else fix
        if (current == old && !deferred) return matched
        val wanted = current.point
        val cached = centre?.let { distance(it, wanted) }
        val local = area?.takeIf { cached != null && cached <= it.radius.coerceIn(12.0,60.0) }
        val fresh = if (deferred || old?.point != wanted || local == null) query() else null
        val result = when {
            local != null && (fresh == null || fresh.roads.isEmpty() ||
                (fresh.radius < 8 && fresh.radius < local.radius)) -> local
            fresh != null && fresh.roads.isNotEmpty() -> {
                centre = wanted
                area = fresh
                fresh
            }
            else -> null
        }
        deferred = result == null
        if (result == null) return null
        matched = matcher.update(current,result.roads)?.point
        observation = current
        return matched
    }
}

/** Phone and projection omit identical follow cameras on delta frames.
 * A late match or unmatch still needs to shift that camera with the car,
 * while an explored map and route overviews retain their own centre. */
internal class StreetFollow {
    private var target: RoadPoint? = null
    private var drawn: RoadPoint? = null

    fun detach() { target = null; drawn = null }

    fun apply(raw: RoadFrame, placed: RoadFrame, camera: RoadCamera?): RoadFrame {
        val pin = raw.pins.firstOrNull { it.id == "car" }?.point
        val point = placed.pins.firstOrNull { it.id == "car" }?.point
        val command = raw.camera
        if (pin == null || point == null || (command != null &&
            (command.target != pin || command.tourFlight != null))) {
            detach()
            return placed
        }
        val next = when {
            command != null -> if (point == pin) command else command.copy(target = point)
            target != pin || camera == null || camera.target != drawn -> {
                detach()
                return placed
            }
            point == drawn -> null
            else -> camera.copy(target = point, animate = false)
        }
        target = pin
        drawn = point
        return if (next === placed.camera) placed else placed.copy(camera = next)
    }
}
