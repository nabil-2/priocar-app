package de.nabil.priocar

import kotlin.math.*

/** All distances are in metres. Zoom uses a 256 dp world at level zero.
 * Normal navigation deliberately uses a legible marker. Between the two views
 * let the ground catch up with the marker, then scale it with the road. */
internal object VehicleCamera {
    data class Dimensions(val length: Double, val midHeight: Double)

    // Same bounds as the vertex shader. Verified against each packaged mesh.
    val sizes = mapOf(
        "bodo" to Dimensions(5.178, 0.604),
        "g63" to Dimensions(5.111, 0.899),
        "golf6r" to Dimensions(4.212, 0.679),
        "gt3rs" to Dimensions(4.658, 0.629),
        "lc70" to Dimensions(5.088, 0.914),
        "rs3" to Dimensions(4.381, 0.656),
        "rs6" to Dimensions(4.995, 0.664),
        "rs7" to Dimensions(5.009, 0.654),
        "s63" to Dimensions(5.459, 0.697),
        "spider" to Dimensions(4.658, 0.554),
    )
    private const val WORLD = 40075016.68557849
    const val NORMALIZED_RADIUS = .815f
    private fun circumference(lat: Double) = WORLD * cos(Math.toRadians(lat.coerceIn(-85.0, 85.0)))

    fun zoom(latitude: Double, usableDp: Double, length: Double): Double {
        // Leave enough room to see the pavement beyond both bumpers and for
        // the wider diagonal as the car turns across the frame.
        val metres = length / .705
        return log2(usableDp.coerceAtLeast(1.0) * circumference(latitude) / (256.0 * metres))
            .coerceIn(14.0, 24.5)
    }

    fun pixelsPerMetre(latitude: Double, zoom: Double, density: Float) =
        density * 256.0 * 2.0.pow(zoom) / circumference(latitude)

    fun diameter(normal: Double, limit: Double, actual: Double, amount: Double): Double {
        if (amount <= 0.0) return normal
        // Blend smoothly across the crossover instead of scaling a 56 dp
        // icon linearly through an exponential map zoom. Some providers cap
        // zoom earlier. In that case the car must stay smaller, too.
        val floor = normal * (1.0 - amount.pow(8))
        val physical = min(actual, limit) * (1 - (1 - amount).pow(4))
        return min(limit, (floor.pow(4) + physical.pow(4)).pow(.25))
    }

    // Smooth angular velocity on arrival at the close-up, then one complete
    // orbit and a gentle slowdown if the driver is still waiting at red.
    fun orbit(seconds: Double): Double {
        val angle = sweep(seconds)
        // Ease past the side profiles. The phase correction and its first
        // derivative vanish at either end of the first circuit.
        if (angle >= 360) return angle
        val radians = Math.toRadians(angle)
        return angle + 4.8 * sin(2 * radians) * (1 - cos(radians))
    }

    private fun sweep(seconds: Double): Double {
        val speed = 360 / 8.05
        val launch = 1.4
        if (seconds < launch) {
            val t = (seconds / launch).coerceIn(0.0, 1.0)
            return speed * launch * t * t * t * (1 - t / 2)
        }
        val s = seconds - launch / 2
        if (s <= 8.05) return s * speed
        val extra = s - 8.05
        val ramp = min(extra, 1.6)
        return 360 + 9 * extra + (speed - 9) * ramp * (1 - ramp / 3.2)
    }
}
