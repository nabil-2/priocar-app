package de.nabil.priocar

import kotlin.math.*
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.Point

/** Ground-anchored, decorative links only. They are never routable streets. */
internal class RoadAccessLayer(style: Style, private val night: Boolean) {
    private val dots = GeoJsonSource("access-dots", empty())
    private val rings = GeoJsonSource("access-rings", empty())
    private var points = emptyList<List<RoadPoint>>()
    private var scale = Int.MIN_VALUE

    init {
        val ink = if (night) "#D7E1EC" else "#45576C"
        val halo = if (night) "#182639" else "#FFFFFF"
        style.addSource(dots)
        style.addSource(rings)
        style.addLayerBelow(CircleLayer("access-dots","access-dots").withProperties(
            circleRadius(2.15f), circleColor(ink), circleStrokeWidth(1.25f), circleStrokeColor(halo)), "pavement-route-border")
        // The socket must remain visible on top of the opaque driving line.
        // The pins and vehicle are installed above it.
        style.addLayerAbove(CircleLayer("access-rings","access-rings").withProperties(
            circleRadius(4.6f), circleColor(halo), circleStrokeWidth(2.1f), circleStrokeColor(ink)), "next")
    }

    private fun empty() = FeatureCollection.fromFeatures(emptyArray<Feature>())

    fun update(arcs: List<List<RoadPoint>>, zoom: Double) {
        if (!zoom.isFinite() || arcs.isEmpty() && points.isEmpty()) return
        val level = (zoom * 4).roundToInt()
        if (points == arcs && level == scale) return
        points = arcs
        scale = level
        val marks = ArrayList<Feature>()
        val ends = ArrayList<Feature>()
        for (arc in arcs.take(2)) {
            if (arc.size != 2) continue
            val path = samples(arc.first(), arc.last(), level * .25)
            if (path.isEmpty()) continue
            for (p in path) marks.add(Feature.fromGeometry(Point.fromLngLat(p.lon,p.lat)))
            ends.add(Feature.fromGeometry(Point.fromLngLat(arc.last().lon, arc.last().lat)))
        }
        dots.setGeoJson(FeatureCollection.fromFeatures(marks))
        rings.setGeoJson(FeatureCollection.fromFeatures(ends))
    }

    companion object {
        // Sample a shallow quadratic arc in local ground coordinates. Cross
        // the date line by the short side. Omit links hidden by the two pins.
        internal fun samples(from: RoadPoint, to: RoadPoint, zoom: Double): List<RoadPoint> {
            if (!zoom.isFinite() || zoom < 0 || zoom > 25) return emptyList()
            val cosLat = cos(Math.toRadians((from.lat + to.lat) * .5)).coerceAtLeast(.01)
            val dx = wrapDegrees(to.lon - from.lon) * cosLat
            val dy = to.lat - from.lat
            val length = hypot(dx, dy)
            if (!length.isFinite() || length * 111320.0 !in 8.0..2050.0) return emptyList()
            val dp = length * 512 * 2.0.pow(zoom) / (360 * cosLat)
            if (dp < 19) return emptyList()
            val count = (dp / 10.5).roundToInt().coerceIn(2, 1024)
            return List(count - 1) { i ->
                val t = (i + 1).toDouble() / count
                val bow = .50 * t * (1.0 - t)
                RoadPoint((from.lat + dy * t + dx * bow).coerceIn(-90.0,90.0),
                    wrapDegrees(from.lon + (dx * t - dy * bow) / cosLat))
            }
        }
    }
}
