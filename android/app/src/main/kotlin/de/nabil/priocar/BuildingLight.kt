package de.nabil.priocar

import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sin

/**
 * One immutable lighting sample per weather change, shared by all city meshes
 * on a surface. Directions point towards the source in local east/north/up.
 * Coefficients multiply the existing display-space material colours. Window
 * emissions and the selected night palette are applied afterwards.
 */
internal class BuildingLight private constructor(
    private val sun: SkyModel.Light,
    val cloud: Double,
    val rain: Double,
    val snow: Double,
    private val night: Boolean
) {
    val day = sun.day
    val twilight = sun.twilight
    val azimuth = sun.direction
    val polar = (90.0 - sun.height).coerceIn(0.0, 90.0)
    private val wet = rain + snow
    private val beam = SkyModel.smooth((sun.height + 1) / 6) * (1 - .85 * cloud) * (1 - .35 * wet)
    private val warmth = twilight * (1 - .75 * cloud)
    private val haze = .10 * cloud * day
    private val cool = .025 * snow - .035 * rain
    private val low = 1 - day

    // Mixed daylight and skylight. Overcast raises the shade floor slightly
    // while the direct beam and glass highlights fall away. Precipitation
    // changes the tone by a few percent, never paints an opaque roof.
    fun asUniforms(): FloatArray {
        val a = Math.toRadians(azimuth)
        val h = Math.toRadians(sun.height)
        return floatArrayOf(
            (sin(a) * cos(h)).toFloat(), (cos(a) * cos(h)).toFloat(), sin(h).toFloat(),
            (beam * (1 - .42 * cloud)).toFloat(),
            (.69 - .105 * low + haze + .066 * warmth + cool).toFloat(),
            (.74 - .09 * low + haze + .012 * warmth + cool).toFloat(),
            (.80 - .04 * low + haze - .055 * warmth + cool + .012 * wet).toFloat(),
            cloud.toFloat(),
            (beam * (.39 + .15 * warmth)).toFloat(),
            (beam * (.34 - .055 * warmth)).toFloat(),
            (beam * (.30 - .16 * warmth)).toFloat(),
            wet.toFloat()
        )
    }

    // MapLibre exposes a single global colour and intensity for standard
    // extrusions. Keep the existing day/night palettes and original opacity.
    val intensity = (.52 * beam).toFloat()
    val color: Int = run {
        val base = if (night) SkyColor(.337, .456, .617) else SkyColor(.922, .965, 1.0)
        val dusk = if (night) SkyColor(.26, .354, .54) else SkyColor(.71, .80, .96)
        val gold = if (night) sun.gold.mix(dusk, .56) else sun.gold
        base.mix(dusk, low)
            .mix(gold, .43 * warmth)
            .mix(SkyColor(.64, .72, .82), .13 * cloud + .12 * rain)
            .mix(SkyColor(.85, .91, 1.0), .09 * snow)
            .argb(1.0)
    }

    companion object {
        fun sample(weather: RoadWeather?, now: Long, night: Boolean): BuildingLight? {
            val w = weather?.takeIf { it.current(now) } ?: return null
            val cloud = if (w.stationAt(now)) w.cloudFraction ?: 0.0 else 0.0
            val kind = w.kindAt(now)
            val amount = if (kind > 0) {
                when (val rate = w.rateAt(now)) {
                    null -> .22
                    0.0 -> 0.0
                    else -> .17 + .83 * (ln(1 + rate) / ln(26.0)).coerceAtMost(1.0)
                }
            } else 0.0
            val snow = when (kind) {
                RoadWeather.SNOW -> amount
                RoadWeather.SLEET -> amount / 3
                else -> 0.0
            }
            return BuildingLight(SkyModel.light(w), cloud, amount - snow, snow, night)
        }

        /** First invalid millisecond, including the independent source TTLs. */
        fun nextExpiry(w: RoadWeather, now: Long): Long {
            var end = w.utcMillis + 90001L
            if (w.kindUntil > now) end = minOf(end, w.kindUntil)
            if (w.rateUntil > now) end = minOf(end, w.rateUntil)
            if (w.stationUntil > now) end = minOf(end, w.stationUntil)
            return end
        }
    }
}
