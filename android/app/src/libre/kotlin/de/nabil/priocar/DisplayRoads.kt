package de.nabil.priocar

import android.graphics.RectF
import android.os.SystemClock
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.geojson.LineString
import org.maplibre.geojson.MultiLineString
import org.maplibre.geojson.Point

/** Read already drawn motor roads only. A single position has one geographic
 * anchor for every zoom, pitch and bearing. Never query on animation frames. */
internal class DisplayRoads {
    private val track = StreetTrack()
    private var identity: String? = null
    private var lastProbe = 0L
    val deferred get() = track.deferred

    fun display(raw: RoadFrame, map: MapLibreMap?, density: Float, width: Int, height: Int): RoadFrame {
        val pin = raw.pins.firstOrNull { it.id == "car" }
        if (pin == null || raw.avatar == "arrow" || raw.streetAccuracy !in .1..30.0 || raw.route.isNotEmpty()) {
            if (identity != null) {
                track.clear()
                identity = null
                lastProbe = 0L
            }
            return raw
        }
        if (raw.avatar != identity) {
            track.clear()
            identity = raw.avatar
            lastProbe = 0L
        }
        val now = SystemClock.elapsedRealtime()
        val fix = StreetMatch.Fix(pin.point,raw.streetCourse,raw.speedMps,raw.streetAccuracy,now)
        val point = track.resolve(fix) {
            if (now - lastProbe < 160L || map == null || map.cameraPosition.zoom < 14.0 ||
                map.style?.isFullyLoaded != true) return@resolve null
            val pixel = map.projection.toScreenLocation(LatLng(pin.point.lat,pin.point.lon))
            if (pixel.x !in 0f..width.toFloat() || pixel.y !in 0f..height.toFloat()) return@resolve null
            lastProbe = now
            val scale = VehicleCamera.pixelsPerMetre(pin.point.lat,map.cameraPosition.zoom+1,density)
            val reach = scale * (24 + 2 * raw.speedMps)
            val r = reach.toFloat().coerceIn(18*density, 160*density)
            val box = RectF(pixel.x-r, pixel.y-r, pixel.x+r, pixel.y+r)
            StreetTrack.Area(collect(map, box), r/scale)
        } ?: return raw
        return raw.copy(pins = raw.pins.map { if (it === pin) it.copy(point = point) else it })
    }

    internal fun collect(map: MapLibreMap, box: RectF): List<StreetMatch.Street> {
        val roads = mutableListOf<StreetMatch.Street>()
        var budget = 1100
        for (f in map.queryRenderedFeatures(box, "street","local")) {
            val tags = f.properties()
            fun tag(key: String) = tags?.get(key)?.takeIf { it.isJsonPrimitive }?.asString
            if (tag("access") in setOf("no","private") || tag("motor_vehicle") == "no") continue
            val direction = when (tag("oneway")) {
                "-1" -> -1
                "yes","true","1" -> 1
                else -> 0
            }
            val level = tag("layer")?.toIntOrNull()?.coerceIn(-7,7) ?: when (tag("brunnel")) {
                "bridge" -> 1
                "tunnel" -> -1
                else -> 0
            }
            fun add(nodes: List<Point>) {
                budget -= nodes.size
                if (budget >= 0 && nodes.size >= 2) roads.add(StreetMatch.Street(
                    nodes.map { RoadPoint(it.latitude(),it.longitude()) },direction,level))
            }
            when (val g = f.geometry()) {
                is LineString -> add(g.coordinates())
                is MultiLineString -> g.coordinates().forEach(::add)
            }
            // Never make a match against a truncated candidate set.
            if (budget < 0) return emptyList()
        }
        return roads
    }
}
