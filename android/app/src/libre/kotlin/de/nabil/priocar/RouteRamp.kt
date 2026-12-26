package de.nabil.priocar

import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.PropertyFactory.lineGradient
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import kotlin.math.*

/** Only a few metres of road need line metrics. Keep those in their own
 * source so long routes and their speed bands remain unchanged on zoom. */
internal class RouteRamp(private val night: Boolean) {
    private var path: List<RoadPoint>? = null
    private var traffic: RouteTraffic? = null
    private var pin: RoadPoint? = null
    private var reach: Double? = null
    private var lead: RouteLead? = null
    private var offset = .0
    val suffix = RouteSuffix()
    private var ramp: List<RoadPoint> = emptyList()
    private var line: String? = null
    private var casing: String? = null

    /** Null denotes an unchanged source. An empty list clears a short tail. */
    fun update(style: Style, frame: RoadFrame, car: RoadPoint?, front: Double?,
               rendered: RoadPoint?): List<RoadPoint>? {
        val bumper = if (frame.guidance && car != null && frame.route.size > 1) front else null
        val point = if (bumper == null) null else car
        val sameRoute = path === frame.route && traffic === frame.routeTraffic
        val tail = frame.route as? RouteTail
        if (!sameRoute || point != pin) lead = null
        if (lead == null && tail != null && rendered != null && point == tail.first()) {
            lead = RouteLead.from(tail, rendered)
        }
        val moving = lead
        val at = moving?.progress(rendered) ?: .0
        if (sameRoute && pin == point && abs(at - offset) < .02 &&
            (bumper == reach || (bumper != null && reach?.let {
                abs(it - bumper) < max(.025, bumper * .009)
            } == true))) return null
        path = frame.route
        traffic = frame.routeTraffic
        pin = point
        reach = bumper
        offset = at
        val fade = if (moving == null) RouteFade.create(frame.route, point, bumper, traffic)
            else RouteFade.create(moving.path, moving.path.first(), bumper, traffic, at, moving.before)
        val next = fade?.ramp.orEmpty()
        val unchanged = next == ramp
        if (!unchanged) {
            val source = style.getSourceAs<GeoJsonSource>("rising") ?: return frame.route
            ramp = next
            if (next.size < 2) source.setGeoJson(FeatureCollection.fromFeatures(emptyArray<Feature>()))
            else source.setGeoJson(LineString.fromLngLats(next.map { Point.fromLngLat(it.lon, it.lat) }))
        }
        if (fade != null && next.size >= 2 && fade.span > 0) {
            fun set(name: String, raw: String) {
                val gradient = lineGradient(Expression.raw(raw))
                style.getLayerAs<LineLayer>(name)?.setProperties(gradient)
                style.getLayerAs<LineLayer>("pavement-$name")?.setProperties(gradient)
            }
            val stroke = gradient(fade, false)
            if (line != stroke) {
                set("rise", stroke)
                line = stroke
            }
            val edge = gradient(fade, true)
            if (casing != edge) {
                set("rise-border", edge)
                casing = edge
            }
        }
        // A zoom changes only the paint while the leading vertices stay
        // fixed. Never compare two long suffixes element by element here.
        return if (sameRoute && unchanged) null else fade?.solid ?: frame.route
    }

    /** MapLibre interpolates colours over the entire LineString. Preserve
     * the two sides of each measured traffic transition, including gaps. */
    internal fun gradient(fade: RouteFade, border: Boolean): String {
        val changes = if (border) emptyList() else fade.colours
        val stops = sortedSetOf(0f, 1f)
        for (i in 0..16) {
            stops.add(((fade.cut + i * fade.length / 16) / fade.span).toFloat().coerceAtMost(1f))
        }
        for ((at, _) in changes) {
            val t = (at / fade.span).toFloat().coerceIn(0f, 1f)
            if (t > 0f) {
                stops.add(max(0f, t - .001f))
                stops.add(t)
            }
        }
        return buildString {
            append("""["interpolate",["linear"],["line-progress"]""")
            var index = -1
            for (progress in stops) {
                while (index + 1 < changes.size &&
                    (changes[index + 1].first / fade.span).toFloat() <= progress) index++
                val colour = if (border) {
                    if (night) "11,49,105" else "17,63,149"
                } else when (changes.getOrNull(index)?.second) {
                    0 -> if (night) "67,207,148" else "35,171,112"
                    1 -> if (night) "255,174,66" else "245,149,22"
                    2 -> if (night) "255,98,88" else "238,66,52"
                    else -> if (night) "67,154,255" else "38,123,255"
                }
                val alpha = fade.opacity(progress * fade.span).toFloat()
                append(",$progress,[\"rgba\",$colour,$alpha]")
            }
            append("]")
        }
    }
}
