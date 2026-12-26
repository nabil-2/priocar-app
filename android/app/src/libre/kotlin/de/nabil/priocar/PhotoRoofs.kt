package de.nabil.priocar

import android.content.Context
import java.io.File
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.util.WeakHashMap
import java.util.concurrent.Executors
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression.*
import org.maplibre.android.style.layers.FillExtrusionLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.sources.GeoJsonOptions
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.style.sources.VectorSource
import org.maplibre.geojson.*
import kotlin.math.*

/** MapLibre extrusions have no geographic texture coordinates. Sample orthophotos on
 * a grid aligned to each building, clipping patches to its roof at the actual height.
 * Only the loaded building query and final source update touch MapLibre on the UI. */
internal class PhotoRoofs(private val style: Style, private val night: Boolean) {
    private var source: GeoJsonSource? = null
    private var target: Viewport? = null
    private var started: Viewport? = null
    private var next = 0L
    private var retries = 0
    private var running = false
    private var pending = false
    private var closed = false
    private val redraw = Runnable {
        pending = false
        draw()
    }

    init {
        main.removeCallbacks(expire)
        viewers[this] = Unit
    }

    fun close() {
        closed = true
        main.removeCallbacks(redraw)
        viewers.remove(this)
        if (viewers.isEmpty()) expireSoon()
        if (source != null) {
            runCatching { style.removeLayer(ID); style.removeSource(ID) }
            source = null
        }
    }

    private var frequent = true
    fun update(road: MapLibreMap, frame: RoadFrame?, full: Boolean = true) {
        frequent = full
        if (closed) return
        val camera = road.cameraPosition
        val p = camera.target
        if (p == null || frame?.satellite != true || !frame.buildings3d || camera.zoom < 15 ||
            p.latitude !in 53.38..53.76 || p.longitude !in 9.71..10.36) {
            if (target != null) {
                target = null
                started = null
                main.removeCallbacks(redraw)
                pending = false
                source?.setGeoJson(empty())
            }
            return
        }
        val view = Viewport(project(p.longitude, p.latitude), frame.performanceMode)
        target = view
        if (started?.matches(view) != true) {
            restore(view.center)
            retries = 0
            schedule()
        }
    }

    private fun schedule() {
        if (pending || running || closed || target == null) return
        pending = true
        main.postDelayed(redraw, max(110L, next - SystemClock.uptimeMillis()))
    }

    private fun draw() {
        val view = target ?: return
        started = view
        val tiles = cache.values.filter { it.near(view.center) }.sortedBy { it.width }
        if (tiles.isEmpty()) return
        val buildings = runCatching {
            style.getSourceAs<VectorSource>("streets")?.querySourceFeatures(arrayOf("building"), null)
        }.getOrNull().orEmpty()
        running = true
        next = SystemClock.uptimeMillis() + if (!frequent) 1550L else if (view.full) 620L else 1000L
        worker.execute {
            val features = runCatching { sample(view, tiles, buildings, night) }.getOrDefault(emptyList())
            main.post {
                running = false
                val current = target ?: return@post
                if (closed) return@post
                if (view.center.distance(current.center) < RADIUS) {
                    runCatching { display(features) }
                    // Building tiles may lag the raster layer on first load.
                    if (features.isEmpty() && retries++ < 2) started = null
                }
                if (started?.matches(current) != true) schedule()
            }
        }
    }

    private fun display(features: List<Feature>) {
        if (features.isEmpty() && source == null) return
        val src = source ?: GeoJsonSource(ID, empty(),
            GeoJsonOptions().withMaxZoom(22).withTolerance(0f)).also {
            style.addSource(it)
            style.addLayerAbove(FillExtrusionLayer(ID, ID).withProperties(
                fillExtrusionBase(get("base")), fillExtrusionHeight(get("top")),
                fillExtrusionColor(toColor(get("tint"))), fillExtrusionOpacity(1f),
                fillExtrusionVerticalGradient(false)), "buildings")
            source = it
        }
        src.setGeoJson(FeatureCollection.fromFeatures(features))
    }

    internal data class XY(val x: Double, val y: Double) {
        fun distance(p: XY) = hypot(x - p.x, y - p.y)
        fun point(): Point = Point.fromLngLat(Math.toDegrees(x / EARTH), Math.toDegrees(atan(sinh(y / EARTH))))
    }

    internal data class Viewport(val center: XY, val full: Boolean) {
        fun matches(other: Viewport) = full == other.full && center.distance(other.center) < 30
    }

    internal class Tile(val west: Double, val north: Double, val width: Double, val pixels: Bitmap) {
        fun near(p: XY) = p.x in (west - RADIUS)..(west + width + RADIUS) &&
            p.y in (north - width - RADIUS)..(north + RADIUS)

        fun pixel(x: Double, y: Double): Int? {
            val u = (x - west) / width
            val v = (north - y) / width
            if (u < 0 || u >= 1 || v < 0 || v >= 1) return null
            return pixels.getPixel((u * pixels.width).toInt(), (v * pixels.height).toInt())
                .takeIf { Color.alpha(it) >= 200 }
        }
    }

    private data class Roof(val distance: Double, val height: Double, val rings: List<List<XY>>)
    private data class Edge(val a: XY, val b: XY) {
        fun at(y: Double) = a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
    }

    // Orient the grid along the longest facade. That keeps rows of windows
    // parallel to the building and avoids wasting samples on a diagonal box.
    private class Axes(edge: Edge) {
        private val origin = edge.a
        private val length = edge.a.distance(edge.b)
        private val u = (edge.b.x - edge.a.x) / length
        private val v = (edge.b.y - edge.a.y) / length
        fun local(p: XY) = XY((p.x - origin.x) * u + (p.y - origin.y) * v,
            (p.y - origin.y) * u - (p.x - origin.x) * v)
        fun world(p: XY) = XY(origin.x + p.x * u - p.y * v, origin.y + p.x * v + p.y * u)
    }

    private data class Patch(val shape: List<XY>, val rgb: Int)

    // Very thin edge patches get little weight, and missing imagery gets none.
    // Derive the base tint from this footprint only. Compress strong highlights
    // and shadows, keeping smaller local changes in the aerial photograph.
    private class RoofColor(private val night: Boolean) {
        private var weight = 0.0
        private var r = 0.0
        private var g = 0.0
        private var b = 0.0

        fun add(local: List<XY>, rgb: Int) {
            var a = local.last()
            var twiceArea = 0.0
            for (p in local) {
                twiceArea += a.x * p.y - a.y * p.x
                a = p
            }
            val w = abs(twiceArea)
            weight += w
            r += w * Color.red(rgb)
            g += w * Color.green(rgb)
            b += w * Color.blue(rgb)
        }

        private fun channel(total: Double, value: Int): Int {
            val mean = if (weight > 0) total / weight else value.toDouble()
            val detail = value - mean
            val tone = mean + .34 * detail / (1 + abs(detail) / 135.0)
            return (tone * if (night) .43 else 1.0).roundToInt().coerceIn(0, 255)
        }

        fun tint(rgb: Int): String {
            val result = Color.rgb(channel(r, Color.red(rgb)), channel(g, Color.green(rgb)), channel(b, Color.blue(rgb)))
            return "#" + Integer.toHexString(result).takeLast(6)
        }
    }

    companion object {
        private const val ID = "photo-roofs"
        private const val EARTH = 6378137.0
        // At Hamburg latitude, 195 projected metres correspond to ~116 m on the ground.
        private const val RADIUS = 195.0
        private val main = Handler(Looper.getMainLooper())
        private val worker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "PrioCar roof sampling").apply { isDaemon = true }
        }
        private val viewers = WeakHashMap<PhotoRoofs, Unit>()
        private val cache = linkedMapOf<Triple<Double, Double, Double>, Tile>()
        private val expire = Runnable { cache.clear() }

        // Briefly retain tiles over a style switch. The renderer may already have
        // the imagery in its own cache and never issue the request a second time.
        private fun expireSoon() {
            main.removeCallbacks(expire)
            main.postDelayed(expire, 30_000L)
        }

        // MapLibre may still have the aerial tiles after a process restart,
        // without repeating a single HTTP callback. Retain the compressed tiles
        // locally so the same photo can also be projected onto its roof.
        private data class Stored(val file: File, val west: Double, val north: Double, val width: Double)
        private var folder: File? = null
        private val stored = LinkedHashMap<String, Stored>()
        private fun record(file: File) {
            val parts = file.name.split('_').mapNotNull { it.toDoubleOrNull() }
            if (parts.size == 3 && parts.all { it.isFinite() } && file.length() in 1..2_000_000L)
                stored[file.name] = Stored(file, parts[0], parts[1], parts[2])
        }

        fun prepare(context: Context) {
            worker.execute {
                val dir = File(context.cacheDir, "aerial-lgv-2026")
                if (!dir.isDirectory && !dir.mkdirs()) return@execute
                folder = dir
                dir.listFiles()?.sortedBy(File::lastModified)?.forEach(::record)
            }
        }

        private fun save(tile: Tile, bytes: ByteArray) {
            val dir = folder ?: return
            val file = File(dir, "${tile.west}_${tile.north}_${tile.width}")
            if (stored.containsKey(file.name) && file.isFile) return
            runCatching {
                file.writeBytes(bytes)
                record(file)
                var bytesUsed = stored.values.sumOf { it.file.length() }
                val it = stored.values.iterator()
                while ((stored.size > 48 || bytesUsed > 16_777_216L) && it.hasNext()) {
                    val old = it.next().file
                    bytesUsed -= old.length()
                    old.delete()
                    it.remove()
                }
            }
        }

        private fun restore(center: XY) {
            val hot = cache.keys.toSet()
            worker.execute {
                stored.values.asSequence().filter { item ->
                    center.x in (item.west-RADIUS)..(item.west+item.width+RADIUS) &&
                        center.y in (item.north-item.width-RADIUS)..(item.north+RADIUS)
                }.sortedBy { it.width }.take(12).forEach { item ->
                    if (Triple(item.west, item.north, item.width) !in hot) {
                        runCatching {
                            val bmp = BitmapFactory.decodeFile(item.file.path) ?: return@runCatching
                            if (bmp.width == 512 && bmp.height == 512)
                                deliver(Tile(item.west, item.north, item.width, bmp))
                        }
                    }
                }
            }
        }

        fun capture(url: String, bytes: ByteArray) {
            val tile = decode(url, bytes) ?: return
            worker.execute { save(tile, bytes) }
            deliver(tile)
        }

        private fun deliver(tile: Tile) {
            main.post {
                val key = Triple(tile.west, tile.north, tile.width)
                cache.remove(key)
                cache[key] = tile
                while (cache.size > 16) cache.remove(cache.keys.first())
                if (viewers.isEmpty()) expireSoon()
                for (viewer in viewers.keys) {
                    if (tile.near(viewer.target?.center ?: continue)) {
                        viewer.started = null
                        viewer.schedule()
                    }
                }
            }
        }

        internal fun decode(url: String, bytes: ByteArray): Tile? {
            if (!url.startsWith(SatelliteStyle.AERIAL.substringBefore('?') + "?") ||
                bytes.isEmpty() || bytes.size > 2_000_000) return null
            val parts = Uri.decode(url.substringAfterLast("&BBOX=", "")).split(',')
            if (parts.size != 4) return null
            val (west, south, east, north) = parts.map { it.toDoubleOrNull()?.takeIf(Double::isFinite) ?: return null }
            val width = east - west
            if (width !in 100.0..1300.0 || abs(north - south - width) > .05) return null
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            if (options.outWidth != 512 || options.outHeight != 512) return null
            options.inJustDecodeBounds = false
            options.inPreferredConfig = Bitmap.Config.ARGB_8888
            return Tile(west, north, width, BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null)
        }

        internal fun project(lon: Double, lat: Double) = XY(EARTH * Math.toRadians(lon),
            EARTH * asinh(tan(Math.toRadians(lat))))

        private fun Feature.metres(name: String): Double {
            val value = getProperty(name)?.takeIf { it.isJsonPrimitive }?.asJsonPrimitive
            return value?.takeIf { it.isNumber }?.asDouble?.takeIf { it.isFinite() } ?: 0.0
        }

        private fun nearby(center: XY, buildings: List<Feature>): List<Roof> {
            val result = mutableListOf<Roof>()
            val seen = hashSetOf<Pair<Double, List<Point>>>()
            val sw = XY(center.x - RADIUS, center.y - RADIUS).point()
            val ne = XY(center.x + RADIUS, center.y + RADIUS).point()
            for (building in buildings) {
                if (building.hasProperty("hide_3d") || CityLandmarks.replaces(building.id())) continue
                val base = max(0.0, building.metres("render_min_height"))
                val height = building.metres("render_height").takeIf { it > base } ?: (base + 8.0)
                val polygons = when (val geometry = building.geometry()) {
                    is Polygon -> listOf(geometry.coordinates())
                    is MultiPolygon -> geometry.coordinates()
                    else -> continue
                }
                for (polygon in polygons) {
                    val outer = polygon.firstOrNull() ?: continue
                    if (outer.size < 4 || polygon.sumOf { it.size } > 256) continue
                    // Most loaded vector features are outside the sampling area.
                    // Discard them before projecting or allocating their rings.
                    if (outer.all { it.longitude() < sw.longitude() } || outer.all { it.longitude() > ne.longitude() } ||
                        outer.all { it.latitude() < sw.latitude() } || outer.all { it.latitude() > ne.latitude() }) continue
                    val rings = polygon.map { ring -> ring.map { project(it.longitude(), it.latitude()) } }
                    val boundary = rings.first()
                    val nearest = XY(center.x.coerceIn(boundary.minOf { it.x }, boundary.maxOf { it.x }),
                        center.y.coerceIn(boundary.minOf { it.y }, boundary.maxOf { it.y }))
                    val distance = nearest.distance(center)
                    if (distance > RADIUS || !seen.add(height to outer)) continue
                    result.add(Roof(distance, height, rings))
                }
            }
            return result.sortedBy { it.distance }
        }

        // Cut a convex trapezoid along a single vertical line.
        private fun cut(points: List<XY>, x: Double, right: Boolean): List<XY> {
            var a = points.lastOrNull() ?: return emptyList()
            val out = ArrayList<XY>(5)
            for (b in points) {
                if ((a.x < x && b.x > x) || (a.x > x && b.x < x)) {
                    out.add(XY(x, a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)))
                }
                if (if (right) b.x >= x else b.x <= x) out.add(b)
                a = b
            }
            return out
        }

        // Split at grid lines AND polygon vertices. Between successive heights
        // the left/right boundaries are straight. Pairing crossings keeps inner
        // courtyards open, including when the building's footprint is concave.
        private fun cells(rings: List<List<XY>>, pitch: Double, visit: (List<XY>) -> Boolean) {
            val edges = rings.flatMap { it.zipWithNext(::Edge) }.filter { it.a.y != it.b.y }
            if (edges.isEmpty()) return
            val ys = edges.flatMapTo(sortedSetOf()) { listOf(it.a.y, it.b.y) }
            val bottom = ys.first()
            val top = ys.last()
            if (top - bottom > RADIUS * 3) return
            var y = ceil(bottom / pitch) * pitch
            while (y < top) { ys.add(y); y += pitch }
            for ((low, high) in ys.zipWithNext()) {
                if (high - low < .01) continue
                val mid = (low + high) / 2
                val sides = edges.filter { (it.a.y > mid) != (it.b.y > mid) }.sortedBy { it.at(mid) }
                for (index in 1 until sides.size step 2) {
                    val a = sides[index - 1]
                    val b = sides[index]
                    val band = listOf(XY(a.at(low), low), XY(b.at(low), low),
                        XY(b.at(high), high), XY(a.at(high), high)).distinct()
                    val left = band.minOf { it.x }
                    val right = band.maxOf { it.x }
                    if (right - left > RADIUS * 3) continue
                    var x = floor(left / pitch) * pitch
                    while (x < right) {
                        val shape = cut(cut(band, x, true), x + pitch, false)
                        if (shape.size >= 3 && shape.maxOf { it.x } - shape.minOf { it.x } > .01 &&
                            !visit(shape)) return
                        x += pitch
                    }
                }
            }
        }

        // Blend samples inside the convex patch so a skylight or a single dark
        // pixel cannot dominate a whole cell. Never sample outside its footprint.
        private fun sampleColor(shape: List<XY>, tiles: List<Tile>): Int? {
            val x = shape.sumOf { it.x } / shape.size
            val y = shape.sumOf { it.y } / shape.size
            val center = tiles.firstNotNullOfOrNull { it.pixel(x, y) } ?: return null
            var r = Color.red(center) * 2
            var g = Color.green(center) * 2
            var b = Color.blue(center) * 2
            var count = 2
            for (p in shape) {
                val color = tiles.firstNotNullOfOrNull { it.pixel((p.x + x) / 2, (p.y + y) / 2) } ?: continue
                r += Color.red(color)
                g += Color.green(color)
                b += Color.blue(color)
                count++
            }
            return Color.rgb((r + count / 2) / count, (g + count / 2) / count, (b + count / 2) / count)
        }

        internal fun sample(view: Viewport, tiles: List<Tile>, buildings: List<Feature>,
                            night: Boolean): List<Feature> {
            if (tiles.isEmpty()) return emptyList()
            val all = ArrayList<Feature>()
            val limit = if (view.full) 1800 else 850
            var budget = limit * 3
            for (roof in nearby(view.center, buildings)) {
                if (all.size >= limit - 8 || budget <= 0) break
                val edge = roof.rings.first().zipWithNext(::Edge).maxByOrNull { it.a.distance(it.b) } ?: continue
                if (edge.a.distance(edge.b) < .01) continue
                val axes = Axes(edge)
                val rings = roof.rings.map { ring -> ring.map(axes::local) }
                val outer = rings.first()
                val box = (outer.maxOf { it.x } - outer.minOf { it.x }) *
                    (outer.maxOf { it.y } - outer.minOf { it.y })
                val detail = when {
                    roof.distance < 65 -> 1.75
                    roof.distance < 120 -> 4.0
                    else -> 7.0
                }
                val remaining = limit - all.size
                val target = if (view.full && roof.distance < 65) 420.0 else 320.0
                val pitch = max(detail, sqrt(box / min(target, remaining * .55))) * (if (view.full) 1.0 else 1.5)
                val patches = ArrayList<Patch>()
                val color = RoofColor(night)
                var complete = true
                cells(rings, pitch) { local ->
                    if (--budget < 0 || patches.size >= remaining) {
                        complete = false
                        return@cells false
                    }
                    val shape = local.map(axes::world)
                    val rgb = sampleColor(shape, tiles) ?: return@cells true
                    color.add(local, rgb)
                    patches.add(Patch(shape, rgb))
                    true
                }
                // Never truncate the last roof at an arbitrary row of pixels.
                if (!complete) continue
                for (patch in patches) {
                    val loop = patch.shape.map { it.point() }.let { it + it.first() }
                    all.add(Feature.fromGeometry(Polygon.fromLngLats(listOf(loop))).apply {
                        addNumberProperty("base", roof.height)
                        addNumberProperty("top", roof.height + .14)
                        addStringProperty("tint", color.tint(patch.rgb))
                    })
                }
            }
            return all
        }

        private fun empty() = FeatureCollection.fromFeatures(emptyArray<Feature>())
    }
}
