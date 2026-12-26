package de.nabil.priocar

import androidx.car.app.model.CarText
import androidx.car.app.model.DateTimeWithZone
import androidx.car.app.model.Distance
import androidx.car.app.navigation.model.*
import java.util.TimeZone
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/** Retain the identity of the offered plan across distance-only updates. */
internal data class CarDetour(val id: Long, val minutes: Int, val metres: Int) {
    val distance: String get() = if (metres < 1000) "$metres m"
        else String.format(java.util.Locale.GERMAN, "%.1f km", metres / 1000.0)

    companion object {
        fun read(value: Any?, remaining: Double?): CarDetour? {
            val row = value as? Map<*, *> ?: return null
            val id = when (val key = row["id"]) {
                is Long -> key
                is Int -> key.toLong()
                else -> return null
            }
            val seconds = (row["saving"] as? Number)?.toDouble() ?: return null
            val fork = (row["untilFork"] as? Number)?.toDouble() ?: return null
            if (id <= 0 || seconds !in 60.0..86400.0 || remaining == null ||
                fork !in 180.0..remaining || fork > 5000) return null
            return CarDetour(id, (seconds / 60).toInt(), (fork / 50).roundToInt() * 50)
        }
    }
}

/** Immutable presentation values. The host can throttle template updates independently
 * of the surface, and does not need a new turn card for every metre of GPS noise. */
internal data class CarTurn(
    val destination: String, val cue: String, val kind: Int, val next: Int, val left: Int,
    val seconds: Long?, val nextSeconds: Long?, val offRoute: Boolean,
    val lanes: TurnLanes? = null, val trafficSource: String? = null,
    val queue: String? = null, val detour: CarDetour? = null, val roadwork: String? = null
) {
    companion object {
        private val roundabout = Regex("""Im Kreisverkehr die ([1-9][0-9]*)[.] Ausfahrt nehmen""")

        fun read(nav: Map<*, *>): CarTurn {
            fun number(key: String) = (nav[key] as? Number)?.toDouble()
                ?.takeIf { it.isFinite() && it >= 0.0 }
            fun text(key: String) = (nav[key] as? String).orEmpty().trim().take(180)
            fun distance(key: String): Int {
                val m = number(key) ?: return 0
                val quantum = when { m >= 1000 -> 100; m >= 100 -> 10; m >= 30 -> 5; else -> 1 }
                return (m / quantum).roundToInt() * quantum
            }
            val cue = text("cue").ifEmpty { "Ziel voraus" }
            val type = text("type")
            val mod = text("modifier")
            val right = mod.endsWith("right")
            val left = mod.endsWith("left")
            val laneMeters = number("laneMeters")
            val turn = number("turn")
            val lanes = if (nav["offRoute"] != true && laneMeters != null &&
                laneMeters > 0.5 && laneMeters <= 400 && turn != null && laneMeters <= turn
            ) {
                TurnLanes.read(nav["lanes"], distance("laneMeters"), laneMeters < turn - 0.5,
                    number("laneSeconds")?.roundToLong())
            } else null
            val kind = when {
                type == "arrive" || cue.startsWith("Ziel") -> Maneuver.TYPE_DESTINATION
                type.contains("roundabout") || type.contains("rotary") -> Maneuver.TYPE_UNKNOWN
                type == "fork" && (left || right) -> if (right) Maneuver.TYPE_FORK_RIGHT else Maneuver.TYPE_FORK_LEFT
                type == "merge" -> if (right) Maneuver.TYPE_MERGE_RIGHT else if (left)
                    Maneuver.TYPE_MERGE_LEFT else Maneuver.TYPE_MERGE_SIDE_UNSPECIFIED
                type == "off ramp" && (left || right) -> if (right) Maneuver.TYPE_OFF_RAMP_NORMAL_RIGHT else Maneuver.TYPE_OFF_RAMP_NORMAL_LEFT
                type == "on ramp" && (left || right) -> if (right) Maneuver.TYPE_ON_RAMP_NORMAL_RIGHT else Maneuver.TYPE_ON_RAMP_NORMAL_LEFT
                else -> when (mod) {
                    "left" -> Maneuver.TYPE_TURN_NORMAL_LEFT
                    "right" -> Maneuver.TYPE_TURN_NORMAL_RIGHT
                    "slight left" -> Maneuver.TYPE_TURN_SLIGHT_LEFT
                    "slight right" -> Maneuver.TYPE_TURN_SLIGHT_RIGHT
                    "sharp left" -> Maneuver.TYPE_TURN_SHARP_LEFT
                    "sharp right" -> Maneuver.TYPE_TURN_SHARP_RIGHT
                    "uturn" -> if (lanes?.rightUTurn == true) Maneuver.TYPE_U_TURN_RIGHT
                        else Maneuver.TYPE_U_TURN_LEFT
                    "straight" -> Maneuver.TYPE_STRAIGHT
                    else -> Maneuver.TYPE_UNKNOWN
                }
            }
            val offRoute = nav["offRoute"] == true
            val seconds = number("remainingSeconds")?.takeIf { it <= 31 * 86400 }?.roundToLong()
            val source = text("trafficSource").takeIf {
                !offRoute && seconds != null && it.length in 1..48 && it.none(Char::isISOControl)
            }
            return CarTurn(text("name").ifEmpty { "Ziel" }, cue, kind, distance("turn"),
                distance("remaining"), seconds,
                number("turnSeconds")?.roundToLong(), offRoute, lanes, source,
                text("queueLabel").takeIf { source != null && it.length in 1..80 && it.none(Char::isISOControl) },
                if (source != null) CarDetour.read(nav["detour"], number("remaining")) else null,
                text("roadworkLabel").takeIf {
                    !offRoute && seconds != null && it.length in 1..80 && it.none(Char::isISOControl)
                })
        }

        private fun distance(m: Int): Distance = when {
            m < 1000 -> Distance.create(m.toDouble(), Distance.UNIT_METERS)
            else -> Distance.create(m / 1000.0, Distance.UNIT_KILOMETERS_P1)
        }

        private fun estimate(m: Int, s: Long, api: Int = 2, label: CarText? = null): TravelEstimate =
            TravelEstimate.Builder(distance(m),
                DateTimeWithZone.create(System.currentTimeMillis() + s * 1000L, TimeZone.getDefault()))
                .setRemainingTimeSeconds(s).apply {
                    if (api >= 5 && label != null) setTripText(label)
                }.build()
    }

    private fun trafficText(): CarText? {
        // WFS advisories are independent of the provider of the travel time.
        val source = trafficSource ?: return roadwork?.let { CarText.Builder(it).build() }
        val fork = detour?.let { "Abzweig in ${it.distance}" }
        val traffic = listOfNotNull(source, fork, queue).joinToString(" · ")
        val detail = listOfNotNull(traffic, roadwork).joinToString(" · ")
        return CarText.Builder(detail).apply {
            if (roadwork != null && traffic != source) addVariant(traffic)
            if (fork != null && queue != null) addVariant("$source · $fork")
            if (detail != source) addVariant(source)
        }.build()
    }

    /** GPS jitter can bounce a rounded turn distance across the 100 m
     * boundary. A genuine new step with identical wording resets it by more
     * than a single 5/10 m display increment near the maneuver. */
    fun newPromptAfter(previous: CarTurn): Boolean =
        destination != previous.destination || kind != previous.kind ||
            cue != previous.cue || next - previous.next > 15

    // Keep the original phrasing for CarVoice. The cue suffix is the road
    // after the turn. The separate GNSS street field describes the current road.
    private fun step(api: Int): Step {
        val action = cue.substringBefore(" · ")
        val road = cue.substringAfter(" · ", "").trim()
        val exit = roundabout.matchEntire(action)?.groupValues?.get(1)
        val short = when {
            exit != null -> "Kreisverkehr, $exit. Ausfahrt"
            road.isNotEmpty() && action.endsWith(" abbiegen") -> action.removeSuffix(" abbiegen")
            else -> action
        }
        val turn = if (road.isEmpty()) short else "$short · $road"
        // Older hosts have no extra ETA text. Preserve the actual turn, its
        // road and the short variant. Voice always uses the unmodified cue.
        val additional = if (api < 5) trafficText() else null
        val text = CarText.Builder(if (additional == null) turn else "$turn · $additional").apply {
            if (additional != null) addVariant(turn)
            if (road.isNotEmpty()) addVariant(short)
            if (exit != null) addVariant("$exit. Ausfahrt")
        }.build()
        return Step.Builder(text).apply {
            if (road.isNotEmpty()) setRoad(road)
            if (kind != Maneuver.TYPE_UNKNOWN) setManeuver(Maneuver.Builder(kind).build())
            if (lanes != null && !lanes.intermediate) lanes.attach(this)
        }.build()
    }

    fun describe(template: NavigationTemplate.Builder, api: Int = 2) {
        if (offRoute) {
            template.setNavigationInfo(MessageInfo.Builder("Route verlassen").build())
        } else {
            // A lane choice can precede the spoken turn by several junctions.
            // Retain the actual turn, but never attach earlier arrows to it.
            template.setNavigationInfo(RoutingInfo.Builder().apply {
                if (lanes?.intermediate == true) {
                    setCurrentStep(lanes.step(), distance(lanes.meters))
                    setNextStep(step(api))
                } else setCurrentStep(step(api), distance(next))
            }.build())
            seconds?.let { template.setDestinationTravelEstimate(estimate(left, it, api, trafficText())) }
        }
    }

    @JvmOverloads
    fun trip(api: Int = 2): Trip = Trip.Builder().apply {
        if (offRoute) setLoading(true) else {
            seconds?.let {
                addDestination(Destination.Builder().setName(destination).build(), estimate(left, it, api, trafficText()))
            }
            if (lanes?.intermediate == true && lanes.seconds != null) {
                val duration = nextSeconds?.let { minOf(it, lanes.seconds) } ?: lanes.seconds
                addStep(lanes.step(), estimate(lanes.meters, duration))
            }
            nextSeconds?.let { addStep(step(api), estimate(next, it)) }
        }
    }.build()

    fun notification(): Pair<String, String> {
        val label = if (next < 1000) "$next m" else String.format(java.util.Locale.GERMAN, "%.1f km", next/1000.0)
        return if (offRoute) "Route verlassen" to destination else "$label · $cue" to destination
    }
}
