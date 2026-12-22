package de.nabil.priocar

import android.os.SystemClock
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression.*
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.sources.GeoJsonOptions
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.style.sources.VectorSource
import org.maplibre.geojson.*
import kotlin.math.*

/** Optional night-only detail. Orbiting the camera does not move the headlights. */
internal class FacadeGlow(private val style: Style) {
    private var source: GeoJsonSource? = null
    private var last: RoadPin? = null
    private var model = ""
    private var retry = 0L
    private var attempts = 0
    private var failed = false

    fun update(frame: RoadFrame?, pin: RoadPin?, close: Boolean) {
        if (failed) return
        if (!close || frame == null || !frame.focus || pin == null ||
            !dipped(frame.vehicleLights)) {
            if (last != null) runCatching { source?.setGeoJson(empty()) }
            last = null
            retry = 0L
            return
        }
        val now = SystemClock.uptimeMillis()
        if (now < retry) return
        val same = pin == last && model == frame.avatar
        if (same && attempts >= 3) return
        attempts = if (same) attempts + 1 else 1
        retry = now + 650
        last = pin
        model = frame.avatar
        runCatching {
            val size = VehicleCamera.sizes[model] ?: return@runCatching
            val p = pin.point
            if (!safe(p) || !pin.rotation.isFinite()) {
                source?.setGeoJson(empty())
                return@runCatching
            }
            val streets = style.getSourceAs<VectorSource>("streets") ?: return@runCatching
            // Only already loaded building tiles. A couple of retries allow for
            // the high-zoom tiles arriving after the start of the animation.
            // The native distance expression can drop even the closest building
            // on overzoomed vector tiles. Check footprint bounds in metres below.
            val buildings = streets.querySourceFeatures(arrayOf("building"), null)
            val patches = cast(p, pin.rotation, size, buildings)
            if (patches.isEmpty()) {
                source?.setGeoJson(empty())
                return@runCatching
            }
            attempts = 3
            val layer = source ?: GeoJsonSource("headlight-wash", empty(),
                GeoJsonOptions().withMaxZoom(22).withTolerance(0f)).also { src ->
                style.addSource(src)
                style.addLayerAbove(FillExtrusionLayer("headlight-wash", "headlight-wash")
                    .withProperties(fillExtrusionBase(get("base")), fillExtrusionHeight(get("top")),
                        fillExtrusionColor(toColor(get("tint"))), fillExtrusionOpacity(.60f),
                        fillExtrusionVerticalGradient(false)), "buildings")
                source = src
            }
            layer.setGeoJson(FeatureCollection.fromFeatures(patches))
        }.onFailure {
            failed = true
            runCatching { source?.setGeoJson(empty()) }
        }
    }

    private fun empty() = FeatureCollection.fromFeatures(emptyArray<Feature>())

    // In this local metric plane +x points across the car to the right,
    // +y along its heading. Polygons are converted back to WGS84 for the map.
    private data class V(val x: Double, val y: Double) {
        operator fun plus(v: V) = V(x + v.x, y + v.y)
        operator fun minus(v: V) = V(x - v.x, y - v.y)
        operator fun times(t: Double) = V(x * t, y * t)
        fun dot(v: V) = x * v.x + y * v.y
        fun cross(v: V) = x * v.y - y * v.x
        val length get() = hypot(x, y)
    }

    private data class Wall(val a: V, val axis: V, val normal: V, val length: Double, val height: Double) {
        fun blocks(lamp: V, ray: V): Boolean {
            val divisor = ray.cross(axis)
            if (abs(divisor) < 1e-6) return false
            val offset = a - lamp
            val t = offset.cross(axis) / divisor
            return t in .001..0.999 && offset.cross(ray) / divisor in 0.0..length
        }
    }

    companion object {
        // A measured lights-off report overrides the visual nighttime default.
        internal fun dipped(mask: Int) = mask in 0..31 && (mask and 16 == 0 || mask and 8 != 0)
        private fun safe(p: RoadPoint) = abs(p.lat) < 85 && abs(p.lon) < 179.99

        internal fun cast(origin: RoadPoint, bearing: Double, size: VehicleCamera.Dimensions,
                          buildings: List<Feature>): List<Feature> {
            if (!safe(origin) || !bearing.isFinite() || buildings.size > 8000) return emptyList()
            val east = 111320 * cos(Math.toRadians(origin.lat))
            val s = sin(Math.toRadians(bearing))
            val c = cos(Math.toRadians(bearing))
            fun local(point: Point): V {
                val x = (point.longitude() - origin.lon) * east
                val y = (point.latitude() - origin.lat) * 111320
                return V(x * c - y * s, x * s + y * c)
            }
            fun geo(v: V) = Point.fromLngLat(origin.lon + (v.x * c + v.y * s) / east,
                origin.lat + (v.y * c - v.x * s) / 111320)
            val nose = size.length * .46
            val reach = size.length * 2.8
            val lamps = listOf(V(-.7, nose), V(.7, nose))
            val walls = linkedSetOf<Wall>()
            val dx = (reach + 2) / east
            val dy = (reach + 2) / 111320
            var scanned = 0
            var budget = 3000
            for (building in buildings) {
                if (building.hasProperty("hide_3d")) continue
                // Match road-style.json's compressed, capped extrusion heights.
                val height = min(14.0, .42 * (building.getNumberProperty("render_height")?.toDouble() ?: 8.0))
                if (!height.isFinite() || height < .12) continue
                val polygons = when (val geometry = building.geometry()) {
                    is Polygon -> listOf(geometry.coordinates())
                    is MultiPolygon -> geometry.coordinates()
                    else -> continue
                }
                for (polygon in polygons) for ((index, ring) in polygon.withIndex()) {
                    scanned += ring.size
                    if (scanned > 150000) return emptyList()
                    if (ring.size < 4 || ring.first() != ring.last()) continue
                    // A long wall can cross the beam with both ends outside it.
                    if (ring.all { it.longitude() < origin.lon - dx } ||
                        ring.all { it.longitude() > origin.lon + dx } ||
                        ring.all { it.latitude() < origin.lat - dy } ||
                        ring.all { it.latitude() > origin.lat + dy }) continue
                    budget -= ring.size
                    if (budget < 0) return emptyList()
                    val points = ring.map(::local)
                    if (points.any { !(it.length < 5000) }) continue
                    var area = 0.0
                    for (i in 1 until points.size) area += points[i - 1].cross(points[i])
                    if (abs(area) < .1) continue
                    val winding = if (index == 0) sign(area) else -sign(area)
                    for (i in 1 until points.size) {
                        val a = points[i - 1]
                        val d = points[i] - a
                        val length = d.length
                        if (length < .05) continue
                        val axis = d * (1 / length)
                        val nearest = a + axis * (-a.dot(axis)).coerceIn(0.0, length)
                        if (nearest.length > reach + 2) continue
                        walls.add(Wall(a, axis, V(axis.y, -axis.x) * winding, length, height))
                        if (walls.size > 96) return emptyList()
                    }
                }
            }
            val result = mutableListOf<Feature>()
            for (wall in walls) {
                val centre = -wall.a.dot(wall.axis)
                var at = max(0.0, centre - reach - 2)
                val end = min(wall.length, centre + reach + 2)
                while (at < end) {
                    val start = wall.a + wall.axis * at
                    at = min(end, at + .24)
                    val finish = wall.a + wall.axis * at
                    val p = (start + finish) * .5
                    if (p.y !in nose + .12..reach || abs(p.x) > 1.2 + .31 * (p.y - nose)) continue
                    var intensity = 0.0
                    for (lamp in lamps) {
                        val ray = p - lamp
                        val cone = 1 - (ray.x / (.40 + ray.y * .31)).pow(2)
                        val incidence = -ray.dot(wall.normal) / ray.length
                        if (cone <= 0 || incidence <= .06 ||
                            walls.any { it !== wall && it.blocks(lamp, ray) }) continue
                        intensity += cone * cone * sqrt(incidence)
                    }
                    intensity = min(1.0, intensity) * (1 - (p.y / reach).pow(2))
                    if (intensity < .06) continue
                    // Offset the front by centimetres to avoid coplanar faces.
                    val out = wall.normal * .045
                    val a = geo(start + out)
                    val shape = Polygon.fromLngLats(listOf(listOf(a, geo(finish + out),
                        geo(finish - out), geo(start - out), a)))
                    val lampHeight = size.midHeight - (p.y - nose) * .012
                    for (band in 0..14) {
                        val low = band * .12
                        val high = min(wall.height - .04, low + .12)
                        if (high <= low) break
                        val power = intensity * exp(-((low + .06 - lampHeight) / .51).pow(2))
                        if (power < .025) continue
                        // Ease into the dark wall tint at the edges of each beam.
                        val rgb = ((26 + 210 * power).toInt() shl 16) or
                            ((32 + 193 * power).toInt() shl 8) or (49 + 180 * power.pow(.78)).toInt()
                        result += Feature.fromGeometry(shape).apply {
                            addNumberProperty("base", low)
                            addNumberProperty("top", high)
                            addStringProperty("tint", "#" + rgb.toString(16))
                        }
                        if (result.size >= 640) return result
                    }
                }
            }
            return result
        }
    }
}
