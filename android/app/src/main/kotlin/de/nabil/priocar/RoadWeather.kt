package de.nabil.priocar

import kotlin.math.*

/** Weather delta shared by phone and projection. All timestamps are UTC epoch
 * milliseconds. Relative animation time is always the monotonic device clock. */
data class RoadWeather(
    val utcMillis: Long,
    val azimuthDeg: Double,
    val elevationDeg: Double,
    val rising: Boolean,
    val kind: Int,
    val mmPerHour: Double?,
    val cloudFraction: Double?,
    val windMps: Double?,
    val windFromDeg: Double?,
    val visibilityKm: Double?,
    val kindUntil: Long,
    val rateUntil: Long,
    val stationUntil: Long,
    val covered: Boolean,
    val reducedMotion: Boolean
) {
    fun current(now: Long) = now - utcMillis in -3000L..90000L
    fun kindAt(now: Long) = if (current(now) && !covered && now < kindUntil) kind else -1
    fun rateAt(now: Long) = mmPerHour?.takeIf { current(now) && !covered && now < rateUntil }
    fun stationAt(now: Long) = current(now) && now < stationUntil

    companion object {
        const val UNKNOWN = -1
        const val DRY = 0
        const val RAIN = 1
        const val SLEET = 2
        const val SNOW = 3
        const val GRAUPEL = 4
        const val HAIL = 5
        const val HEAVY_HAIL = 6

        fun read(value: Any?): RoadWeather? {
            val a = value as? DoubleArray ?: return null
            if (a.size != 15 || a.any { !it.isFinite() } ||
                a[0] !in 1.0..4102444800000.0 || a[1] !in 0.0..360.0 ||
                a[2] !in -90.0..90.0 || a[4] !in -1.0..6.0 || a[4] % 1 != 0.0 ||
                listOf(3,13,14).any { a[it] != 0.0 && a[it] != 1.0 }) return null
            val utc = a[0].toLong()
            fun until(i: Int, minutes: Int): Long = a[i].toLong().takeIf {
                it > utc && it - utc <= minutes * 60000L
            } ?: 0L
            fun sample(i: Int, max: Double) = a[i].takeIf { it in 0.0..max }
            return RoadWeather(utc, a[1] % 360, a[2], a[3] == 1.0, a[4].toInt(),
                sample(5, 1200.0), sample(6, 1.0), sample(7, 100.0), sample(8, 360.0),
                sample(9, 200.0), until(10,15), until(11,15), until(12,90),
                a[13] == 1.0, a[14] == 1.0)
        }
    }
}

/** Linear RGB, gamma-encoded only when transferred to the Android canvas. */
internal data class SkyColor(val red: Double, val green: Double, val blue: Double) {
    fun mix(b: SkyColor, t: Double): SkyColor {
        val u = t.coerceIn(0.0, 1.0)
        return SkyColor(red + (b.red-red)*u, green + (b.green-green)*u, blue + (b.blue-blue)*u)
    }
    fun argb(alpha: Double): Int {
        fun channel(value: Double): Int {
            val x = value.coerceIn(0.0, 1.0)
            val s = if (x <= .0031308) 12.92*x else 1.055*x.pow(1/2.4)-.055
            return (s*255).roundToInt()
        }
        return ((alpha.coerceIn(0.0,1.0)*255).roundToInt() shl 24) or
            (channel(red) shl 16) or (channel(green) shl 8) or channel(blue)
    }
}

/** MapLibre vertical field of view is 2 atan(1/3). Positions are in units
 * of viewport height around the actual padded camera target. */
internal object SkyModel {
    data class Light(val sky: SkyColor, val gold: SkyColor, val direction: Double,
                     val twilight: Double, val day: Double, val height: Double)
    data class Ray(val x: Double, val y: Double, val horizon: Double)
    fun smooth(t: Double): Double {
        val x = t.coerceIn(0.0,1.0)
        return x*x*(3-2*x)
    }

    // NOAA apparent elevation approximation. Preserve the geometric value
    // on the wire for geometry and other consumers.
    fun apparent(h: Double): Double {
        val t = tan(Math.toRadians(h))
        val arcseconds = when {
            h > 85 -> 0.0
            h > 5 -> 58.1/t - .07/t.pow(3) + .000086/t.pow(5)
            h > -.575 -> 1735 + h*(-518.2 + h*(103.4 + h*(-12.79 + h*.711)))
            else -> -20.772/t
        }
        return h + arcseconds/3600
    }

    fun light(w: RoadWeather): Light {
        val h = apparent(w.elevationDeg)
        val day = smooth((h+6)/18)
        val glow = smooth((h+9)/8)*(1-smooth((h-1)/13))
        val dark = SkyColor(.035, .066, .16)
        val diffuse = if (w.rising) SkyColor(.21,.45,.74) else SkyColor(.35,.25,.53)
        val sky = dark.mix(diffuse, smooth((h+12)/11)).mix(SkyColor(.49,.78,.98), day)
        val band = if (w.rising) SkyColor(1.0,.54,.19) else SkyColor(1.0,.24,.082)
        return Light(sky, band, w.azimuthDeg, glow, day, h)
    }

    fun project(light: Light, bearing: Double, tilt: Double): Ray? {
        if (tilt < 1 || tilt > 85) return null
        val pitch = Math.toRadians(tilt)
        val h = Math.toRadians(light.height)
        val angle = Math.toRadians(light.direction-bearing)
        val right = sin(angle)*cos(h)
        val forward = cos(angle)*cos(h)
        val up = sin(h)
        val depth = forward*sin(pitch)-up*cos(pitch)
        if (forward <= 0 || depth < .05) return null
        return Ray(1.5*right/depth, -1.5*(forward*cos(pitch)+up*sin(pitch))/depth, -1.5/tan(pitch))
    }
}

/** Boundary changes interpolate each type separately. Alternating GPS
 * samples do not repeatedly restart the particles at the top of the map. */
internal class WeatherBlend {
    private val start = DoubleArray(10)
    private val end = DoubleArray(10)
    val current = DoubleArray(10)
    private var since = 0L
    private var initialized = false
    val wet get() = (1..6).any { current[it] > .001 }
    val cloud get() = current[7]
    val windRight get() = current[8]
    val haze get() = current[9]
    var moving = false
        private set

    fun update(w: RoadWeather, now: Long, elapsed: Long, bearing: Double, still: Boolean) {
        val t = SkyModel.smooth((elapsed-since)/1600.0)
        val station = w.stationAt(now)
        val kind = w.kindAt(now)
        val rate = w.rateAt(now)
        val amount = when {
            rate == null -> .22
            rate == 0.0 -> 0.0
            else -> .17 + .83 * (ln(1+rate)/ln(26.0)).coerceAtMost(1.0)
        }
        val speed = if (station && w.windFromDeg != null && w.windMps != null)
            -w.windMps * sin(Math.toRadians(w.windFromDeg-bearing)) else 0.0
        val cloud = if (station) w.cloudFraction ?: 0.0 else 0.0
        val fog = if (station && w.visibilityKm != null) 1-SkyModel.smooth(w.visibilityKm/5) else 0.0
        var changed = false
        for (i in current.indices) {
            current[i] = start[i] + t*(end[i]-start[i])
            val desired = when (i) {
                7 -> cloud
                8 -> speed
                9 -> fog
                kind -> if (kind > 0) amount else 0.0
                else -> 0.0
            }
            // Camera rotation is direct. It cannot reset the blend clock.
            if (i == 8 || w.covered && i < 7 || !initialized || still) {
                current[i] = desired
                start[i] = desired
            } else if (end[i] != desired) {
                changed = true
            }
            end[i] = desired
        }
        if (changed) {
            since = elapsed
            current.copyInto(start)
        }
        moving = changed || t < 1 && initialized && !still && start.indices.any { start[it]!=end[it] }
        initialized = true
    }
}
