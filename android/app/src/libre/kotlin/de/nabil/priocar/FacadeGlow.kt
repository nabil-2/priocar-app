package de.nabil.priocar

import android.content.res.AssetManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.util.concurrent.Executors
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression.*
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.sources.GeoJsonOptions
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.style.sources.VectorSource
import org.maplibre.geojson.*
import kotlin.math.*

/** Vehicle heading is geographic, independent of the orbit camera. Interpolate
 * from the visible heading when GPS reports the next part of a turn. */
internal class VehicleHeading {
    private var start = 0.0
    private var goal = Double.NaN
    private var began = 0L
    private var duration = 0L

    fun turn(target: Double, now: Long, animate: Boolean) {
        if (target == goal && animate) return
        val current = if (goal.isFinite() && animate) at(now) else target
        val arc = wrapDegrees(target - current)
        goal = target
        start = target - arc
        began = now
        duration = if (abs(arc) < .15) 0L else (72 + abs(arc) * 2.8).toLong().coerceAtMost(240)
    }

    fun moving(now: Long) = now - began < duration
    fun at(now: Long): Double {
        if (!moving(now) || duration == 0L) return goal
        val t = ((now - began).toDouble() / duration).coerceIn(0.0, 1.0)
        return start + (goal - start) * t * t * (3 - 2 * t)
    }
}

/** Only MapLibre operations run on the UI thread. The two displays share one
 * worker, each with at most one active cast and a single latest pending pose. */
internal class FacadeGlow(private val style: Style, private val assets: AssetManager?) {
    private data class Beam(val point: RoadPoint, val heading: Double, val size: VehicleCamera.Dimensions)
    private var source: GeoJsonSource? = null
    private val ui = Handler(Looper.getMainLooper())
    private var requested: Beam? = null
    private var previous: Beam? = null
    private var origin: RoadPoint? = null
    private var buildings = emptyList<Feature>()
    private var readAt = 0L
    private var next = 0L
    private var interval = 0L
    private var attempts = 0
    private var generation = 0
    private var pending = false
    private var running = false
    private var disposed = false
    private val redraw = Runnable {
        pending = false
        draw()
    }

    fun update(frame: RoadFrame?, pin: RoadPin, full: Boolean = true) {
        if (disposed) return
        val size = frame?.avatar?.let { VehicleCamera.sizes[it] }
        if (frame == null || size == null || !frame.buildings3d ||
            !safe(pin.point) || !pin.rotation.isFinite() || !dipped(frame.vehicleLights)) {
            clear()
            return
        }
        interval = when {
            !full -> 155L
            ThermalProbe.level >= 2 -> 120L
            !frame.performanceMode -> 100L
            ThermalProbe.level > 0 -> 85L
            else -> 55L
        }
        val beam = Beam(pin.point, pin.rotation, size)
        if (requested == beam) return
        requested = beam
        if (attempts > 0 && pending) {
            ui.removeCallbacks(redraw)
            pending = false
            next = 0L
        }
        attempts = 0
        enqueue()
    }

    private fun enqueue() {
        if (pending || running || requested == null || disposed) return
        pending = true
        ui.postAtTime(redraw, max(next, SystemClock.uptimeMillis()))
    }

    fun clear() {
        if (requested == null) return
        generation++
        ui.removeCallbacks(redraw)
        pending = false
        previous = null
        requested = null
        buildings = emptyList()
        origin = null
        next = 0L
        runCatching { source?.setGeoJson(empty()) }
    }

    fun dispose() {
        disposed = true
        generation++
        requested = null
        ui.removeCallbacks(redraw)
        buildings = emptyList()
        source = null
    }

    private fun draw() {
        val beam = requested ?: return
        val now = SystemClock.uptimeMillis()
        val p = beam.point
        val cached = origin
        val moved = cached == null || abs(cached.lat - p.lat) > .00022 ||
            abs(cached.lon - p.lon) * cos(Math.toRadians(p.lat)) > .00022
        // Query the loaded tiles only, never on every bearing or camera update.
        if (moved || attempts > 0 || now - readAt >= 1500 || (buildings.isEmpty() && now - readAt >= 300)) {
            val streets = style.getSourceAs<VectorSource>("streets") ?: return
            buildings = runCatching { streets.querySourceFeatures(arrayOf("building"), null) }
                .getOrDefault(emptyList())
            readAt = now
            origin = p
        }
        val stamp = generation
        val tiles = buildings
        next = now + interval
        previous = beam
        running = true
        worker.execute {
            val patches = runCatching {
                val local = assets?.let { DistrictWalls.near(p, it) }
                cast(p, beam.heading, beam.size, tiles, highBeam = true, districts = local)
            }.getOrDefault(emptyList())
            ui.post {
                running = false
                val current = requested ?: return@post
                if (stamp == generation && abs(wrapDegrees(current.heading - beam.heading)) < 20 &&
                    abs(current.point.lat - p.lat) < .00008 &&
                    abs(current.point.lon - p.lon) * cos(Math.toRadians(p.lat)) < .00008) {
                    runCatching { display(patches) }.onFailure { clear() }
                }
                if (previous != current) enqueue()
                else if (patches.isEmpty() && ++attempts < 3) {
                    // New vector tiles may arrive after the initial stationary pose.
                    next = SystemClock.uptimeMillis() + 450
                    enqueue()
                }
            }
        }
    }

    private fun display(patches: List<Feature>) {
        if (patches.isEmpty()) {
            source?.setGeoJson(empty())
            return
        }
        val layer = source ?: GeoJsonSource("headlight-wash", empty(),
            GeoJsonOptions().withMaxZoom(22).withTolerance(0f)).also { src ->
            style.addSource(src)
            style.addLayerAbove(FillExtrusionLayer("headlight-wash", "headlight-wash")
                .withProperties(fillExtrusionBase(get("base")), fillExtrusionHeight(get("top")),
                    fillExtrusionColor(toColor(get("tint"))), fillExtrusionOpacity(.86f),
                    fillExtrusionVerticalGradient(false)), "buildings")
            source = src
        }
        layer.setGeoJson(FeatureCollection.fromFeatures(patches))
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

    private data class Wall(val a: V, val axis: V, val normal: V, val length: Double,
                            val base: Double, val height: Double) {
        fun shadow(lamp: V, ray: V, lampHeight: Double): ClosedFloatingPointRange<Double>? {
            val divisor = ray.cross(axis)
            if (abs(divisor) < 1e-6) return null
            val offset = a - lamp
            val t = offset.cross(axis) / divisor
            if (t !in .001..0.999 || offset.cross(ray) / divisor !in 0.0..length) return null
            // Project the occluder's vertical interval onto the receiving wall.
            // This preserves the beam beneath an overhang and above a low wall.
            return (lampHeight + (base - lampHeight) / t)..(lampHeight + (height - lampHeight) / t)
        }
    }

    private data class Ray(val dipped: Double, val high: Double,
                           val shadows: List<ClosedFloatingPointRange<Double>>)

    companion object {
        private val worker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "PrioCar facade lighting").apply { isDaemon = true }
        }
        // A measured lights-off report overrides the visual nighttime default.
        internal fun dipped(mask: Int) = mask in 0..31 && (mask and 16 == 0 || mask and 8 != 0)
        private fun safe(p: RoadPoint) = abs(p.lat) < 85 && abs(p.lon) < 179.99

        private fun Feature.metres(name: String): Double? {
            val n = getProperty(name)?.takeIf { it.isJsonPrimitive }?.asJsonPrimitive
            return n?.takeIf { it.isNumber }?.asDouble?.takeIf { it.isFinite() }
        }

        internal fun cast(origin: RoadPoint, bearing: Double, size: VehicleCamera.Dimensions,
                          buildings: List<Feature>, highBeam: Boolean = false,
                          districts: DistrictWalls? = null): List<Feature> {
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
            val near = size.length * 2.8
            val reach = if (highBeam) 48.0 else near
            val maxHeight = if (highBeam) 5.2 else 1.8
            val offset = size.bodyWidth * .38
            val lamps = listOf(V(-offset, nose), V(offset, nose))
            val walls = linkedSetOf<Wall>()
            // These wall segments have the actual survey positions. Keep
            // their lower and upper bounds for passages and raised wings.
            districts?.visit(origin, east, reach + 2) { x, y, u, v, base, height ->
                val a = V(x * c - y * s, x * s + y * c)
                val b = V(u * c - v * s, u * s + v * c)
                // A segmented curtain wall behind the car cannot receive
                // light or cast a shadow in front of either lamp.
                if (max(a.y, b.y) < nose || min(a.y, b.y) > reach) return@visit
                val width = max(offset, 1.2) + .31 * (min(reach, max(a.y, b.y)) - nose)
                if (max(a.x, b.x) < -width || min(a.x, b.x) > width) return@visit
                val d = b - a
                val length = d.length
                if (length < .05 || base >= maxHeight) return@visit
                val axis = d * (1 / length)
                val nearest = a + axis * (-a.dot(axis)).coerceIn(0.0, length)
                if (nearest.length <= reach + 2) {
                    walls.add(Wall(a, axis, V(axis.y, -axis.x), length, base, height))
                }
            }
            if (walls.size > 320) return emptyList()
            val dx = (reach + 2) / east
            val dy = (reach + 2) / 111320
            var scanned = 0
            var budget = 3000
            for (building in buildings) {
                if (building.hasProperty("hide_3d")) continue
                // OpenMapTiles gives absolute roof and base heights. A skybridge
                // above the uppermost beam neither glows nor blocks the light.
                val base = max(0.0, building.metres("render_min_height") ?: 0.0)
                if (base >= maxHeight) continue
                val height = building.metres("render_height")?.takeIf { it > base } ?: (base + 8.0)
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
                        walls.add(Wall(a, axis, V(axis.y, -axis.x) * winding, length, base, height))
                        if (walls.size > 320) return emptyList()
                    }
                }
            }
            val result = mutableListOf<Feature>()
            for (wall in walls.sortedBy { abs(it.normal.dot(it.a)) }) {
                if (lamps.all { (it - wall.a).dot(wall.normal) <= 0 }) continue
                val centre = -wall.a.dot(wall.axis)
                var at = max(0.0, centre - reach - 2)
                val end = min(wall.length, centre + reach + 2)
                while (at < end) {
                    val start = wall.a + wall.axis * at
                    at = min(end, at + max(.155, start.y * .033))
                    val finish = wall.a + wall.axis * at
                    val p = (start + finish) * .5
                    if (p.y !in nose + .12..reach || abs(p.x) > 1.2 + .31 * (p.y - nose)) continue
                    val lampHeight = size.midHeight - (p.y - nose) * .012
                    val upper = size.midHeight + (p.y - nose) * .017
                    val rays = ArrayList<Ray>(2)
                    for (lamp in lamps) {
                        val ray = p - lamp
                        val cone = 1 - (ray.x / (.40 + ray.y * .31)).pow(2)
                        val inner = 1 - (ray.x / (.47 + ray.y * .19)).pow(2)
                        val incidence = -ray.dot(wall.normal) / ray.length
                        if (incidence <= .025 || (cone <= 0 && inner <= 0)) continue
                        val low = if (p.y < near && cone > 0) cone * cone * sqrt(incidence) else 0.0
                        val high = if (highBeam && inner > 0) inner * inner * sqrt(incidence) else 0.0
                        if (low + high < .02) continue
                        val shadows = mutableListOf<ClosedFloatingPointRange<Double>>()
                        for (other in walls) {
                            if (other === wall) continue
                            val shadow = other.shadow(lamp, ray, size.midHeight) ?: continue
                            if (shadow.endInclusive < wall.base || shadow.start > maxHeight) continue
                            shadows += shadow
                            if (shadow.start <= wall.base && shadow.endInclusive >= maxHeight) break
                        }
                        rays += Ray(low, high, shadows)
                    }
                    if (rays.isEmpty()) continue
                    val nearFalloff = max(0.0, 1 - (p.y / near).pow(2))
                    val farFalloff = (1 - (p.y / reach).pow(2)) / (1 + (p.y / 36).pow(2))
                    // Offset the front by centimetres to avoid coplanar faces.
                    val out = wall.normal * .05
                    val a = geo(start + out)
                    val shape = Polygon.fromLngLats(listOf(listOf(a, geo(finish + out),
                        geo(finish - out), geo(start - out), a)))
                    val step = if (highBeam) max(.12, p.y * .012) else .12
                    val spread = .55 + .045 * (p.y - nose)
                    for (band in 0 until ceil(maxHeight / step).toInt()) {
                        val low = max(band * step, wall.base)
                        val high = min(min(wall.height - .04, maxHeight), (band + 1) * step)
                        if (low >= wall.height) break
                        if (high <= low) continue
                        val z = (low + high) * .5
                        var intensity = 0.0
                        var longRange = 0.0
                        for (ray in rays) {
                            if (ray.shadows.any { z in it }) continue
                            intensity += ray.dipped
                            longRange += ray.high
                        }
                        if (intensity + longRange < .025) continue
                        val dipped = min(1.0, intensity) * nearFalloff * exp(-((z - lampHeight) / .51).pow(2))
                        val highPower = min(1.0, longRange) * farFalloff * exp(-((z - upper) / spread).pow(2))
                        val power = 1 - (1 - dipped) * (1 - highPower)
                        if (power < .025) continue
                        // Ease into the dark wall tint at the edges of each beam.
                        val rgb = ((57 + 198 * power).toInt() shl 16) or
                            ((73 + 178 * power).toInt() shl 8) or (92 + 151 * power.pow(.84)).toInt()
                        result += Feature.fromGeometry(shape).apply {
                            addNumberProperty("base", low)
                            addNumberProperty("top", high)
                            addStringProperty("tint", "#" + rgb.toString(16))
                        }
                        if (result.size >= 960) return result
                    }
                }
            }
            return result
        }
    }
}
