package de.nabil.priocar

import kotlin.math.PI
import kotlin.math.cos

/** One motor per display. UTC validates the observations. Only uptime moves
 * the blades, so a weather refresh cannot restart a stroke or skip a turn. */
internal class WiperMotion {
    companion object {
        const val MIN_DIAMETER = 144f
    }

    private enum class Pace(val sweep: Long, val rest: Long) {
        OCCASIONAL(1440, 5500),
        INTERMITTENT(1360, 2300),
        FREQUENT(1280, 700),
        STEADY(1200, 0),
        FAST(1000, 0),
        MAXIMUM(840, 0)
    }

    private fun pace(weather: RoadWeather, utc: Long): Pace? {
        // Visual load on the glass. Wet snow clings, dry flakes and ice
        // pellets clear more readily. These are animation choices only.
        val weight = when (weather.kindAt(utc)) {
            RoadWeather.RAIN -> 1.0
            RoadWeather.SLEET -> 1.4
            RoadWeather.SNOW -> .5
            RoadWeather.GRAUPEL -> .7
            RoadWeather.HAIL -> 1.2
            RoadWeather.HEAVY_HAIL -> 1.8
            else -> return null
        }
        val rate = weather.rateAt(utc) ?: return Pace.OCCASIONAL
        val load = rate * weight
        return when {
            !load.isFinite() || load <= 0 -> null
            load <= .5 -> Pace.OCCASIONAL
            load <= 1.5 -> Pace.INTERMITTENT
            load <= 3.0 -> Pace.FREQUENT
            load <= 7.5 -> Pace.STEADY
            load <= 15.0 -> Pace.FAST
            else -> Pace.MAXIMUM
        }
    }

    private var started = 0L
    private var cycle: Pace? = null
    var phase = 0f
        private set
    // No callback when stopped. Intermittent wiping sleeps at the cowl.
    var delayMillis: Long? = null
        private set

    fun reset() {
        cycle = null
        phase = 0f
        delayMillis = null
    }

    fun advance(weather: RoadWeather?, utc: Long, uptime: Long, diameter: Float,
                animate: Boolean, fast: Boolean) {
        if (weather == null || weather.reducedMotion || !animate || diameter < MIN_DIAMETER) {
            reset()
            return
        }
        val target = pace(weather, utc)
        val active = cycle
        val elapsed = uptime - started
        if (active == null || elapsed < 0) {
            started = uptime
            cycle = target
        } else if (target == null) {
            if (elapsed == 0L || elapsed >= active.sweep) {
                reset()
                return
            }
            // Mirror onto the return half at exactly the current angle.
            if (elapsed < active.sweep / 2) started = uptime - (active.sweep - elapsed)
        } else if (active != target && elapsed >= active.sweep) {
            // Complete the current stroke. An increase in rainfall can
            // shorten the rest immediately, without jumping mid-stroke.
            val parkedAt = started + active.sweep
            // Anchor the new rest at the actual return to the cowl, even
            // when the rate changes several times during that same rest.
            started = if (uptime < parkedAt + target.rest) parkedAt - target.sweep else uptime
            cycle = target
        }
        val speed = cycle ?: return reset()
        val period = speed.sweep + speed.rest
        val within = (uptime - started) % period
        started = uptime - within
        if (within >= speed.sweep) {
            phase = 0f
            delayMillis = period - within
        } else {
            phase = (.5 - .5 * cos(2 * PI * within / speed.sweep)).toFloat()
            delayMillis = if (fast) 24L else 42L
        }
    }
}
