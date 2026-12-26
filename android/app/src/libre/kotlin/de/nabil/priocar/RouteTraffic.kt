package de.nabil.priocar

import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** Distances refer to the untrimmed route. The moving head and the unchanged
 * suffix share these offsets, including when a car host requests an overview. */
class RouteTraffic private constructor(
    private val offsets: DoubleArray,
    private val bands: List<Band>
) {
    // Unknown sections retain the normal blue route. Never infer free flow.
    private data class Band(val end: Double, val level: Int?)

    companion object {
        private const val EPSILON = 1e-10 // Less than a millimetre in radians.

        internal fun read(path: List<RoadPoint>, rows: Any?): RouteTraffic? {
            if (path.size < 2 || rows !is List<*> || rows.isEmpty()) return null
            val bands = mutableListOf<Band>()
            fun extend(end: Double, level: Int?) {
                if (bands.isNotEmpty() && bands.last().level == level) bands.removeAt(bands.lastIndex)
                bands.add(Band(end, level))
            }
            var covered = 0.0
            for (row in rows) {
                if (row !is List<*> || row.size != 3) return null
                val from = (row[0] as? Number)?.toDouble() ?: return null
                val to = (row[1] as? Number)?.toDouble() ?: return null
                val level = (row[2] as? Number)?.toDouble() ?: return null
                if (from !in covered..1.0 || to !in from..1.0 || from == to ||
                    level !in 0.0..2.0 || level != level.toInt().toDouble()) return null
                if (from > covered) extend(from, null)
                extend(to, level.toInt())
                covered = to
            }
            if (covered < 1.0) extend(1.0, null)
            val offsets = DoubleArray(path.size)
            for (i in 1 until path.size) {
                offsets[i] = offsets[i - 1] + arc(path[i - 1], path[i])
            }
            val total = offsets.last()
            if (!total.isFinite() || total <= 0.0) return null
            return RouteTraffic(offsets, bands.map { it.copy(end = it.end * total) })
        }

        // Haversine in radians. A constant Earth radius cancels for fractions.
        internal fun arc(a: RoadPoint, b: RoadPoint): Double {
            val dy = sin(Math.toRadians(b.lat - a.lat) * .5)
            val dx = sin(Math.toRadians(b.lon - a.lon) * .5)
            val h = dy * dy + cos(Math.toRadians(a.lat)) * cos(Math.toRadians(b.lat)) * dx * dx
            return 2 * asin(sqrt(h.coerceIn(0.0, 1.0)))
        }
    }

    /** Return the colour at the bumper and every change inside the short
     * transparent section. Distances are angular offsets from its start. */
    internal fun changes(remaining: Int, head: RoadPoint, next: RoadPoint,
                         cut: Double, span: Double): List<Pair<Double, Int?>> {
        if (remaining !in 2..offsets.size || span <= 0.0) return emptyList()
        val i = offsets.size - remaining
        val begin = (offsets[i + 1] - arc(head, next)).coerceIn(offsets[i], offsets[i + 1]) + cut
        val found = bands.binarySearch { it.end.compareTo(begin + EPSILON) }
        var index = if (found < 0) -found - 1 else found + 1
        val result = mutableListOf<Pair<Double, Int?>>()
        var at = begin
        while (index < bands.size && at < begin + span) {
            val part = bands[index++]
            result.add((at - begin) to part.level)
            at = part.end
        }
        return result
    }

    /** The approach source receives just the first two points but needs the
     * size of the whole visible tail. The rest starts on an original vertex. */
    internal fun features(path: List<RoadPoint>, remaining: Int = path.size): FeatureCollection {
        val result = mutableListOf<Feature>()
        if (path.size < 2 || remaining !in path.size..offsets.size) {
            return FeatureCollection.fromFeatures(result)
        }
        val first = offsets.size - remaining
        val next = offsets[first + 1]
        var at = (next - arc(path[0], path[1])).coerceIn(offsets[first], next)
        // Seeking from the current segment avoids walking all prior intervals
        // on every GPS fix. Repeated visits to one street stay independent.
        val found = bands.binarySearch { it.end.compareTo(at + EPSILON) }
        var band = if (found < 0) -found - 1 else found + 1
        if (band == bands.size) return FeatureCollection.fromFeatures(result)
        fun RoadPoint.point() = Point.fromLngLat(lon, lat)
        var points = mutableListOf(path.first().point())
        fun finish() {
            if (points.size < 2) return
            result.add(Feature.fromGeometry(LineString.fromLngLats(points)).apply {
                bands[band].level?.let { addNumberProperty("flow", it) }
            })
        }
        for (i in 1 until path.size) {
            val end = offsets[first + i]
            if (end <= at) continue
            val a = path[i - 1]
            val b = path[i]
            while (bands[band].end + EPSILON < end) {
                val t = (bands[band].end - at) / (end - at)
                val cut = if (t <= 0) points.last() else Point.fromLngLat(
                    wrapDegrees(a.lon + wrapDegrees(b.lon - a.lon) * t),
                    a.lat + (b.lat - a.lat) * t
                )
                if (t > 0) points.add(cut)
                finish()
                points = mutableListOf(cut)
                band++
            }
            points.add(b.point())
            at = end
        }
        finish()
        return FeatureCollection.fromFeatures(result)
    }
}
