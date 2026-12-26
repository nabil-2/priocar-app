package de.nabil.priocar

import kotlin.math.*

/** All distances are in metres. Zoom uses a 256 dp world at level zero.
 * Normal navigation deliberately uses a legible marker. Between the two views
 * let the ground catch up with the marker, then scale it with the road. */
internal object VehicleCamera {
    data class Dimensions(val length: Double, val midHeight: Double, val bodyWidth: Double)

    // The width is the painted body, excluding the tips of the mirrors and
    // spoilers. The first two bounds also drive the parked camera and shader.
    val sizes = mapOf(
        "bodo" to Dimensions(5.178, 0.604, 2.00),
        "g63" to Dimensions(5.111, 0.899, 1.82),
        "golf6r" to Dimensions(4.212, 0.679, 1.77),
        "gt3rs" to Dimensions(4.658, 0.629, 1.94),
        "lc70" to Dimensions(5.088, 0.914, 1.68),
        "rs3" to Dimensions(4.381, 0.656, 1.86),
        "rs6" to Dimensions(4.995, 0.664, 1.94),
        "rs7" to Dimensions(5.009, 0.654, 1.94),
        "s63" to Dimensions(5.459, 0.697, 1.95),
        "spider" to Dimensions(4.658, 0.554, 1.94),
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

    // The standard style paints a two-lane main road. "street-border"
    // at MapLibre z19 spans 78.73 dp and doubles at each subsequent zoom.
    // The camera uses a 256 dp world (one level higher). Extend this
    // bound through the crossover with the normal marker around z19.
    fun lanePixels(zoom: Double, density: Float): Double {
        val z = (zoom - 1).coerceIn(16.0, 21.5)
        val road = when {
            z < 18 -> 20 + 15.4 * (2.0.pow(z - 16) - 1) / 3
            z < 19 -> 35.4 + (78.73 - 35.4) * (2.0.pow(z - 18) - 1)
            else -> 78.73 * 2.0.pow(z - 19)
        }
        return density * road * .5
    }

    fun navigationDiameter(size: Dimensions, density: Float, zoom: Double,
                           pixelsPerMetre: Double, limit: Double,
                           amount: Double): Double {
        val normal = 56.0 * density
        val physical = pixelsPerMetre * size.length / NORMALIZED_RADIUS
        // Automatic inspection frames the whole model. A manual pinch should
        // keep magnifying the surface after a bumper leaves the viewport.
        val inspection = diameter(normal, limit, physical, amount)
        if (amount >= 1.0) return inspection
        val lane = lanePixels(min(zoom, 21.0), density)
        val marker = max(normal, lane * 1.08 * size.length / (size.bodyWidth * NORMALIZED_RADIUS))
        // Preserve the familiar navigation marker up to z20. Above it, blend
        // into physical metres, with no screen-size clamp or flat zoom range.
        // Interpolate in log-space since each extra level doubles the scale.
        val start = 21.0
        val end = 24.5
        val from = max(marker, physical * 2.0.pow(start - zoom))
        val to = max(from * 1.08, physical * 2.0.pow(end - zoom))
        val navigation = if (zoom <= start) max(marker, physical)
            else from * (to / from).pow(((zoom - start) / (end - start)).coerceAtMost(1.0))
        val u = ((amount - .52) / .48).coerceIn(0.0, 1.0)
        val mix = u * u * (3 - 2 * u)
        return navigation + (inspection - navigation) * mix
    }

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
    // One circuit in 72 seconds after an eased two-second launch. This
    // stays continuous even after hours parked. Only the angle is wrapped.
    fun slowOrbit(seconds: Double): Double {
        val t = seconds.coerceAtLeast(0.0)
        val u = min(t / 2.0, 1.0)
        return 5.0 * (if (t >= 2.0) t - 1.0 else t * u * u * (1 - u / 2.0))
    }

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
