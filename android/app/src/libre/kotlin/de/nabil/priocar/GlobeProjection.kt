package de.nabil.priocar

import kotlin.math.*

/** Inverse of earth.cpp at a finger position, including the transition
 * from the globe to the SDK's flat projection. Space has no address. */
internal object GlobeProjection {
    fun level(zoom: Double, height: Int, density: Float) =
        max(0.0, zoom - max(0.0, log2(height / (512.0 * density))))

    fun pick(centre: RoadPoint, bearing: Double, level: Double, width: Int, height: Int,
             x: Float, y: Float, flat: RoadPoint): RoadPoint? {
        if (level >= 1.7 || width == 0 || height == 0) return flat
        val radius = .43 * min(width, height) * 2.0.pow(level * 1.28)
        val px = (x - width * .5) / radius
        val py = (height * .5 - y) / radius
        val angle = Math.toRadians(bearing)
        val r = hypot(px, py)
        val t = ((level - .60) / 1.10).coerceIn(0.0, 1.0)
        val blend = t*t*(3 - 2*t)
        if (r > 1.0 && blend < .5) return null
        val east = (px * cos(angle) + py * sin(angle)) / max(1.0, r)
        val north = (py * cos(angle) - px * sin(angle)) / max(1.0, r)
        val depth = sqrt(max(0.0, 1 - r*r))
        val latitude = Math.toRadians(centre.lat)
        val lat = Math.toDegrees(asin((north * cos(latitude) + depth * sin(latitude)).coerceIn(-1.0,1.0)))
        val lon = centre.lon + Math.toDegrees(atan2(east, depth * cos(latitude) - north * sin(latitude)))
        return RoadPoint(lat + (flat.lat-lat) * blend, wrapDegrees(lon + wrapDegrees(flat.lon-lon) * blend))
    }
}
