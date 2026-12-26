package de.nabil.priocar

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.lang.ref.WeakReference
import java.io.IOException
import java.net.URLEncoder
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.WeakHashMap
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONObject
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.sources.GeoJsonSource

// Use the same slot for both feeds and raster refreshes. The first symbol
// can be a contour label below the roads. Traffic belongs on the pavement,
// before street names and solid facades, never over a building's roof.
internal const val TRAFFIC_ANCHOR = "pavement-route-border"
internal fun JSONObject.withTrafficLayer(traffic: JSONObject): String {
    val layers = getJSONArray("layers")
    val ordered = JSONArray()
    val anchors = setOf(TRAFFIC_ANCHOR, "buildings", "alternatives", "route-border")
    var inserted = false
    for (i in 0 until layers.length()) {
        val layer = layers.getJSONObject(i)
        if (!inserted && layer.optString("id") in anchors) {
            ordered.put(traffic)
            inserted = true
        }
        ordered.put(layer)
    }
    if (!inserted) ordered.put(traffic)
    return put("layers", ordered).toString()
}

/**
 * Measured traffic, independent of routing and the base map. The municipal
 * feeds use different geometry and condition codes. Publish only validated
 * lines, with no interpolation across gaps or streets without a measurement.
 */
internal object TrafficFlow {
    private const val SOURCE = "traffic-flow"
    private const val EMPTY = """{"type":"FeatureCollection","features":[]}"""
    private const val HH = "https://api.hamburg.de/datasets/v1/verkehrslage/collections/verkehrslage/items"
    private const val HH_WFS = "https://geodienste.hamburg.de/wfs_hh_verkehrslage" +
        "?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature&TYPENAMES=de.hh.up:verkehrslage" +
        "&outputFormat=application%2Fgeo%2Bjson&srsName=CRS:84&count=5000"
    private const val COLOGNE = "https://www.stadt-koeln.de/externe-dienste/open-data/traffic.php"
    private const val BORDEAUX = "https://datahub.bordeaux-metropole.fr/api/explore/v2.1/catalog/datasets/ci_trafi_l/exports/geojson"
    private const val NANTES = "https://data.nantesmetropole.fr/api/explore/v2.1/catalog/datasets/" +
        "244400404_fluidite-axes-routiers-nantes-metropole/exports/geojson"
    private const val BCN = "https://opendata-ajuntament.barcelona.cat/data/dataset/" +
        "8319c2b1-4c21-4962-9acd-6db4c5ff1148/resource/2d456eb5-4ea6-4f68-9794-2f3f1a58a933/download"
    private const val BCN_ROADS = "https://opendata-ajuntament.barcelona.cat/data/dataset/" +
        "1090983a-1c40-4609-8620-14ad49aae3ab/resource/1d6c814c-70ef-4147-aa16-a49ddb952f72/download"
    private const val CREDIT = "Verkehrslage Hamburg · Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende" +
        " · dl-de/by-2-0 · Darstellung angepasst · Stadt Köln, Amt für Verkehrsmanagement · dl-de/zero-2-0" +
        " · Bordeaux Métropole · Licence Ouverte · Nantes Métropole · ODbL" +
        " · Ajuntament de Barcelona · CC BY 4.0 · Darstellung angepasst"
    private const val MINUTE = 60_000L
    private const val MAX_BYTES = 4_000_000L

    fun apply(base: String, night: Boolean): String {
        val root = JSONObject(base)
        val sources = root.getJSONObject("sources")
        if (sources.has(SOURCE)) return base
        sources.put(SOURCE, JSONObject().put("type", "geojson").put("data", JSONObject(EMPTY))
            .put("attribution", CREDIT).put("maxzoom", 16))
        val colors = if (night) listOf("#43cf94", "#ffae42", "#ff6258", "#d83062")
            else listOf("#23ab70", "#f59516", "#ee4234", "#9d163f")
        val traffic = JSONObject().put("id", SOURCE).put("type", "line").put("source", SOURCE)
            .put("minzoom", 9)
            .put("layout", JSONObject().put("line-cap", "round").put("line-join", "round"))
            .put("paint", JSONObject()
                .put("line-color", JSONArray().put("match").put(JSONArray().put("get").put("flow"))
                    .put(1).put(colors[0]).put(2).put(colors[1]).put(3).put(colors[2]).put(4).put(colors[3])
                    .put("transparent"))
                .put("line-opacity", if (night) .84 else .91)
                .put("line-width", JSONArray("""["interpolate",["linear"],["zoom"],9,1.3,12,2.1,15,3.8,18,5.6,21,9]"""))
                // Opposite carriageways can share a centerline. Keep both
                // visible and leave room for the selected route in the middle.
                .put("line-offset", JSONArray("""["interpolate",["linear"],["zoom"],9,0.65,12,1.2,15,4.6,17,7,21,14]""")))
        return root.withTrafficLayer(traffic)
    }

    private fun inside(url: String, lon: Double, lat: Double) = when (url) {
        COLOGNE -> lon in 6.81..7.14 && lat in 50.86..51.06
        BORDEAUX -> lon in -0.75..-0.47 && lat in 44.73..44.92
        NANTES -> lon in -1.76..-1.37 && lat in 47.13..47.33
        BCN -> lon in 2.08..2.25 && lat in 41.32..41.47
        else -> lon in 8.0..12.7 && lat in 52.0..55.3
    }
    private val cityFeeds = listOf(COLOGNE, BORDEAUX, NANTES, BCN)

    /** Request a rounded map region, never the device location or route.
     * Zoomed out, request only major roads rather than silently truncating
     * the city network at the Hamburg service's feature limit. */
    internal fun request(lat: Double, lon: Double, zoom: Double): String? {
        if (!zoom.isFinite() || zoom < 9) return null
        cityFeeds.firstOrNull { inside(it, lon, lat) }?.let { return it }
        if (lon !in 8.28..12.22 || lat !in 52.25..54.90) return null
        val main = zoom < 12.5
        val halfWidth = when {
            main -> .40
            zoom < 14 -> .05
            else -> .025
        }
        val halfHeight = halfWidth * .6
        val x = (lon / halfWidth).roundToInt()
        val y = (lat / halfHeight).roundToInt()
        fun value(v: Double) = (v * 1000).roundToInt() / 1000.0
        val bbox = listOf(value((x - 1) * halfWidth), value((y - 1) * halfHeight),
            value((x + 1) * halfWidth), value((y + 1) * halfHeight)).joinToString(",")
        val filter = if (main) "&filter=strassenklasse%20IN%20(%27Autobahn%27,%27Hauptverkehrsstra%C3%9Fe%27)" else ""
        return "$HH?bbox=$bbox&limit=5000&f=json$filter"
    }

    /** Hamburg publishes the same GeoJSON observations via WFS. Keep the
     * exact rounded area and classes, including in the wider regional view. */
    internal fun hamburgBackup(url: String): String? {
        if (!url.startsWith("$HH?bbox=")) return null
        val bbox = url.substringAfter("?bbox=").substringBefore('&')
        val parts = bbox.split(',')
        if (parts.size != 4 || parts.any { it.toDoubleOrNull()?.isFinite() != true }) return null
        if (!url.contains("&filter=")) return "$HH_WFS&bbox=$bbox,CRS:84"

        // WFS cannot combine its BBOX parameter with FILTER. Include the
        // envelope inside the filter so it never downloads the entire city.
        val (west,south,east,north) = parts
        fun road(name: String) = "<PropertyIsEqualTo><ValueReference>de.hh.up:strassenklasse</ValueReference>" +
            "<Literal>$name</Literal></PropertyIsEqualTo>"
        val filter = """<Filter xmlns="http://www.opengis.net/fes/2.0" xmlns:gml="http://www.opengis.net/gml/3.2" xmlns:de.hh.up="https://registry.gdi-de.org/id/de.hh.up">""" +
            """<And><BBOX><ValueReference>de.hh.up:geom</ValueReference><gml:Envelope srsName="CRS:84">""" +
            "<gml:lowerCorner>$west $south</gml:lowerCorner><gml:upperCorner>$east $north</gml:upperCorner>" +
            "</gml:Envelope></BBOX><Or>" + road("Autobahn") + road("Hauptverkehrsstraße") + "</Or></And></Filter>"
        return "$HH_WFS&FILTER=" + URLEncoder.encode(filter, "UTF-8")
    }

    internal data class Snapshot(
        val geoJson: String, val refreshAt: Long, val expires: Long, val source: String,
        val observations: Int, val measured: Long, val oldReadings: Boolean
    ) {
        // Only a route comparison needs a second representation. Build it once
        // on a worker from the same validated lines that appear on the map.
        private val segments by lazy {
            val features = JSONObject(geoJson).getJSONArray("features")
            val result = mutableListOf<Map<String, Any>>()
            for (i in 0 until features.length()) {
                val feature = features.getJSONObject(i)
                val props = feature.getJSONObject("properties")
                val level = when (props.getInt("flow")) {
                    1 -> 0
                    2, 3 -> 1
                    4 -> 2
                    else -> continue
                }
                val coords = feature.getJSONObject("geometry").getJSONArray("coordinates")
                val points = DoubleArray(coords.length() * 2)
                var distinct = false
                for (j in 0 until coords.length()) {
                    val point = coords.getJSONArray(j)
                    points[j * 2] = point.getDouble(1)
                    points[j * 2 + 1] = point.getDouble(0)
                    if (points[j * 2] != points[0] || points[j * 2 + 1] != points[1]) distinct = true
                }
                if (!distinct) continue
                result.add(mapOf(
                    "source" to source, "level" to level,
                    "noticedAt" to props.getLong("noticedAt"), "expiresAt" to expires,
                    // A geometry's vertex order alone does not establish traffic direction.
                    "directed" to false, "points" to points
                ))
            }
            result
        }

        fun roadFlow(now: Long): List<Map<String, Any>> =
            if (now >= expires) emptyList() else segments
    }

    private class Lines(val url: String, val now: Long) {
        private val lines = StringBuilder("""{"type":"FeatureCollection","features":[""")
        private var expires = now + 10 * MINUTE
        private var refresh = now + 5 * MINUTE
        private var observations = 0
        private var measured = 0L
        private var oldReadings = false
        fun append(path: JSONArray, state: Int, stamp: Long, lifetime: Long = 12 * MINUTE) {
            if (stamp !in (now - lifetime + 1)..(now + MINUTE)) {
                if (stamp in 1..(now - lifetime)) oldReadings = true
                return
            }
            if (path.length() !in 2..12_000) return
            val start = lines.length
            if (lines.last() != '[') lines.append(',')
            lines.append("""{"type":"Feature","properties":{"flow":""").append(state)
                .append(""","noticedAt":""").append(stamp)
                .append("""},"geometry":{"type":"LineString","coordinates":[""")
            for (i in 0 until path.length()) {
                val point = path.optJSONArray(i)
                val lon = (point?.opt(0) as? Number)?.toDouble()
                val lat = (point?.opt(1) as? Number)?.toDouble()
                if (lon == null || lat == null || !inside(url, lon, lat)) {
                    lines.setLength(start)
                    return
                }
                if (i > 0) lines.append(',')
                lines.append('[').append(lon).append(',').append(lat).append(']')
            }
            lines.append("]}}")
            observations++
            measured = maxOf(measured, stamp)
            expires = minOf(expires, stamp + lifetime)
            refresh = minOf(refresh, maxOf(now + MINUTE, stamp + 6 * MINUTE))
        }

        fun snapshot(): Snapshot {
            if (lines.last() == '[') refresh = now + MINUTE
            val source = when (url) {
                COLOGNE -> "Köln"
                BORDEAUX -> "Bordeaux"
                NANTES -> "Nantes"
                BCN -> "Barcelona"
                else -> "Hamburg"
            }
            return Snapshot(lines.append("]}").toString(), minOf(refresh, expires), expires, source,
                observations, measured, oldReadings)
        }
    }

    /** Parsing and GeoJSON conversion run on the OkHttp dispatcher. */
    internal fun decode(url: String, raw: String, now: Long, served: Long, roads: String? = null): Snapshot {
        require(served in (now - 2 * MINUTE)..(now + MINUTE))
        val lines = Lines(url, now)
        if (url == BCN) {
            barcelona(lines, raw, requireNotNull(roads))
            return lines.snapshot()
        }
        val cologne = url == COLOGNE
        val data = JSONObject(raw)
        val rows = data.getJSONArray("features")
        require(rows.length() <= 5000)
        if (cologne) {
            require(data.getString("geometryType") == "esriGeometryPolyline")
            require(data.getJSONObject("spatialReference").getInt("wkid") == 4258)
        } else {
            require(data.getString("type") == "FeatureCollection")
        }
        val stamps = mutableMapOf<String, Long>()
        for (i in 0 until rows.length()) {
            val item = rows.optJSONObject(i) ?: continue
            val geo = item.optJSONObject("geometry") ?: continue
            if (cologne) {
                // Amt für Verkehrsmanagement, DL-DE Zero. No per-segment
                // timestamps. Bound the life of this response by HTTP Date.
                val state = when (item.optJSONObject("attributes")?.opt("auslastung")) {
                    0 -> 1
                    1 -> 3
                    2 -> 4
                    else -> continue // 16 missing sensor, 32 event only
                }
                val paths = geo.optJSONArray("paths") ?: continue
                for (j in 0 until paths.length()) {
                    lines.append(paths.optJSONArray(j) ?: continue, state, served, 10 * MINUTE)
                }
                continue
            }
            if (geo.optString("type") != "LineString") continue
            val props = item.optJSONObject("properties") ?: continue
            val state = when (url) {
                BORDEAUX -> when (props.optString("etat")) {
                    "FLUIDE" -> 1
                    "DENSE" -> 2
                    "EMBOUTEILLE" -> 3
                    "PARALYSE" -> 4
                    else -> continue
                }
                NANTES -> when (props.optString("couleur_tp")) {
                    "3" -> 1
                    "4" -> 2
                    "5" -> 3
                    "6" -> 4
                    else -> continue
                }
                else -> when (props.optString("zustandsklasse")) {
                    "fliessend" -> 1
                    "dicht" -> 2
                    "zäh" -> 3
                    "gestaut" -> 4
                    else -> continue
                }
            }
            val value = when (url) {
                BORDEAUX -> props.optString("mdate")
                NANTES -> props.optString("mf1_hd")
                // Hamburg's zeitstempel can contain local civil time with a Z
                // suffix. Use only its explicit UTC field for data age.
                else -> props.optString("zeitstempel_utc").trim().replace(' ', 'T').removeSuffix("Z") + "Z"
            }
            val stamp = stamps.getOrPut(value) {
                runCatching { Instant.parse(value).toEpochMilli() }.getOrDefault(0)
            }
            lines.append(geo.optJSONArray("coordinates") ?: continue, state, stamp)
        }
        return lines.snapshot()
    }

    /** Barcelona publishes a separate street network. The last field in
     * trams is a 15-minute prediction. Only join the current observation. */
    private fun barcelona(lines: Lines, raw: String, roads: String) {
        val format = DateTimeFormatter.ofPattern("uuuuMMddHHmmss")
        val zone = ZoneId.of("Europe/Madrid")
        val readings = mutableMapOf<Int, Pair<Int, Long>>()
        for (line in raw.lineSequence()) {
            val fields = line.split('#')
            if (fields.size != 4) continue
            val id = fields[0].toIntOrNull() ?: continue
            val state = when (fields[2]) {
                "1", "2" -> 1
                "3" -> 2
                "4" -> 3
                "5" -> 4
                else -> continue // no sensor or closed street
            }
            val stamp = runCatching {
                val local = LocalDateTime.parse(fields[1], format)
                local.toInstant(zone.rules.getValidOffsets(local).single()).toEpochMilli()
            }.getOrNull() ?: continue
            readings[id] = state to stamp
        }
        for (line in roads.lineSequence()) {
            val id = line.substringBefore(',').toIntOrNull() ?: continue
            val (state, stamp) = readings[id] ?: continue
            val xy = line.substringAfterLast(",\"", "").substringBefore('"').split(',')
            if (xy.size !in 4..24000 || xy.size % 2 != 0) continue
            val points = JSONArray()
            for (i in xy.indices step 2) {
                val x = xy[i].toDoubleOrNull()
                val y = xy[i + 1].toDoubleOrNull()
                if (x == null || y == null || !x.isFinite() || !y.isFinite()) break
                points.put(JSONArray().put(x).put(y))
            }
            if (points.length() == xy.size / 2) lines.append(points, state, stamp)
        }
    }

    // All state below belongs to the main looper. A phone and the Android Auto
    // surface viewing the same patch share a single request and memory copy.
    private val main = Handler(Looper.getMainLooper())
    private val client by lazy {
        OkHttpClient.Builder().callTimeout(14, TimeUnit.SECONDS).followRedirects(false).build()
    }
    private var preferBackupUntil = 0L

    private class View(var url: String? = null, var shown: Snapshot? = null) {
        var zoomedOut = false
        var events: WeakReference<RoadEvents>? = null
        var status: Status? = null
    }

    internal data class Status(val state: String, val area: String?, val count: Int, val measured: Long)
    internal fun status(snapshot: Snapshot?, now: Long, failed: Boolean, supported: Boolean, zoomedOut: Boolean): Status {
        val current = snapshot?.takeIf { it.expires > now && supported && !zoomedOut }
        val state = when {
            zoomedOut -> "zoom"
            !supported -> "region"
            current != null && current.observations > 0 -> if (failed) "cached" else "ready"
            failed -> "unavailable"
            current == null -> "loading"
            current.oldReadings -> "old"
            else -> "empty"
        }
        return Status(state, current?.source, current?.observations ?: 0, current?.measured ?: 0L)
    }

    private val views = WeakHashMap<Style, View>()
    private val pending = mutableMapOf<String, Delivery>()
    private class Listener(val owner: Any, val receive: (Snapshot?) -> Unit)
    private val listeners = mutableMapOf<String, MutableList<Listener>>()
    private val cache = linkedMapOf<String, Snapshot>()
    private val retry = mutableMapOf<String, Long>()
    private var queued = false
    private val update = Runnable {
        queued = false
        startRequests()
    }

    fun refresh(style: Style, road: MapLibreMap, events: RoadEvents) {
        if (!style.isFullyLoaded || style.getSourceAs<GeoJsonSource>(SOURCE) == null) return
        val camera = road.cameraPosition
        val url = camera.target?.let { request(it.latitude, it.longitude, camera.zoom) }
        val view = views.getOrPut(style) { View() }
        view.zoomedOut = camera.zoom < 9
        if (view.events?.get() !== events) {
            view.events = WeakReference(events)
            view.status = null
        }
        val changed = view.url != url
        view.url = url
        if (changed) cancelUnused()
        val now = System.currentTimeMillis()
        publish(style, view, now)
        if (url != null && !pending.containsKey(url) && !queued &&
            (cache[url]?.refreshAt ?: 0L) <= now && (retry[url] ?: 0L) <= now) {
            queued = true
            main.postDelayed(update, 350)
        }
    }

    fun release(style: Style?) {
        views.remove(style ?: return)
        cancelUnused()
    }

    /** One rounded area or a city-wide public feed. Never send the route,
     * destination, or a request for a region outside the map's coverage. */
    fun roadFlow(owner: Any, lat: Double, lon: Double, receive: (Snapshot?) -> Unit) {
        val area = request(lat, lon, 13.0) ?: return receive(null)
        val now = System.currentTimeMillis()
        val detail = request(lat, lon, 15.0)
        val urls = listOfNotNull(area, detail).distinct()
        val saved = urls.mapNotNull { cache[it] }.filter { it.expires > now }
        saved.firstOrNull { it.refreshAt > now }?.let { return receive(it) }
        val url = urls.firstOrNull { it in pending } ?: area
        if ((retry[url] ?: 0L) > now) return receive(saved.firstOrNull())
        listeners.getOrPut(url) { mutableListOf() }.add(Listener(owner, receive))
        startRequests(listOf(url))
    }

    fun cancelRoadFlow(owner: Any) {
        for (group in listeners.values) group.removeAll { it.owner === owner }
        listeners.entries.removeAll { it.value.isEmpty() }
        cancelUnused()
    }

    private fun cancelUnused() {
        val it = pending.iterator()
        while (it.hasNext()) {
            val (key, call) = it.next()
            if (key !in listeners && views.values.none { view -> view.url == key }) {
                it.remove()
                call.cancel()
            }
        }
        if (views.isEmpty()) {
            main.removeCallbacks(update)
            main.removeCallbacks(expire)
            queued = false
        }
    }

    // Remove old readings at their actual cutoff, even between idle events.
    private val expire = Runnable {
        val now = System.currentTimeMillis()
        for ((style, view) in views) publish(style, view, now)
    }

    private fun publish(style: Style, view: View, now: Long) {
        if (!style.isFullyLoaded) return
        val url = view.url
        val current = url?.let { cache[it] }?.takeIf { it.expires > now }
        val info = status(current, now, url != null && (retry[url] ?: 0L) > now, url != null, view.zoomedOut)
        if (info != view.status) {
            view.status = info
            view.events?.get()?.trafficState(info.state, info.area, info.count, info.measured)
        }
        // Keep still-valid overlapping tiles while the next area is being fetched.
        // Never label the previous area as measurements for the new one.
        val snapshot = current ?: view.shown?.takeIf { info.state == "loading" && it.expires > now }
        if (view.shown === snapshot) return
        val source = style.getSourceAs<GeoJsonSource>(SOURCE) ?: return
        source.setGeoJson(snapshot?.geoJson ?: EMPTY)
        view.shown = snapshot
        main.removeCallbacks(expire)
        val next = views.values.mapNotNull { it.shown?.expires }.filter { it > now }.minOrNull()
        if (next != null) main.postDelayed(expire, next - now)
    }

    private fun fetch(url: String, transport: Call.Factory = client) = transport.newCall(Request.Builder().url(url)
        .header("User-Agent", "PrioCar/Android").header("Cache-Control", "no-cache").build())

    private fun read(response: Response): String {
        require(response.isSuccessful)
        val source = requireNotNull(response.body).source()
        require(!source.request(MAX_BYTES + 1))
        return source.readUtf8()
    }

    // Only the static street index is reused. Observations always have their
    // own timestamps. At most one Barcelona request runs per process.
    @Volatile private var network: Pair<Long, String>? = null
    private fun barcelonaNetwork(): String {
        val now = System.currentTimeMillis()
        network?.takeIf { it.first > now }?.let { return it.second }
        val csv = fetch(BCN_ROADS).execute().use { read(it) }
        require(csv.startsWith("\"Tram\","))
        network = (now + 360 * MINUTE) to csv
        return csv
    }

    private fun startRequests(urls: List<String> = views.values.mapNotNull { it.url }.distinct()) {
        val now = System.currentTimeMillis()
        cache.entries.removeAll { it.value.expires <= now }
        retry.entries.removeAll { it.value <= now }
        for (url in urls) {
            if (pending.containsKey(url) || retry.containsKey(url) || (cache[url]?.refreshAt ?: 0) > now) continue
            val delivery = Delivery(
                url, preferBackupUntil > SystemClock.elapsedRealtime(),
                prefer = { wfs -> preferBackupUntil = if (wfs) SystemClock.elapsedRealtime() + 3 * MINUTE else 0L },
                done = { result -> complete(url, result) }
            )
            pending[url] = delivery
            delivery.start()
        }
    }

    // One shared deadline, one retry at most, always for the original rounded
    // rectangle. Never retry quota/permission errors or follow redirects.
    internal fun mayRetry(code: Int?, invalid: Boolean) =
        code == null || code in 502..504 || (code in 200..299 && invalid)

    /** Main-loop owner. Network and decoding stay on the OkHttp dispatcher.
     * Canceling the last viewer also cancels a queued fallback continuation. */
    internal class Delivery(
        private val url: String,
        private val preferWfs: Boolean,
        private val transport: Call.Factory = client,
        private val prefer: (Boolean) -> Unit,
        private val done: (Snapshot?) -> Unit
    ) {
        private var active: Call? = null
        private val deadline = SystemClock.elapsedRealtime() + 14_000L

        fun start() {
            val wfs = hamburgBackup(url)
            if (preferWfs && wfs != null) attempt(wfs, url) else attempt(url, wfs)
        }

        fun cancel() {
            val running = active
            active = null
            running?.cancel()
        }

        private fun attempt(endpoint: String, alternate: String?, stale: Snapshot? = null) {
            val call = fetch(endpoint, transport)
            val remaining = (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(1L)
            // Give the preferred endpoint a head start, but leave the second
            // server time to return the same area if the first stalls.
            val headStart = if (endpoint == url) 5_000L else 8_000L
            val budget = if (alternate != null) minOf(remaining, headStart) else remaining
            call.timeout().timeout(budget, TimeUnit.MILLISECONDS)
            active = call
            call.enqueue(object : Callback {
                private fun finished(code: Int?, snapshot: Snapshot?) {
                    val outdated = snapshot != null && snapshot.observations == 0 && snapshot.oldReadings
                    main.post {
                        if (active !== call) return@post
                        active = null
                        if (alternate != null && mayRetry(code, snapshot == null || outdated)) {
                            prefer(endpoint == url)
                            if (deadline - SystemClock.elapsedRealtime() >= 350L) {
                                attempt(alternate, null, snapshot)
                                return@post
                            }
                        }
                        done(snapshot ?: stale)
                    }
                }

                override fun onFailure(call: Call, e: IOException) = finished(null, null)
                override fun onResponse(call: Call, response: Response) {
                    val code = response.code
                    val snapshot = runCatching {
                        response.use {
                            val raw = read(it)
                            val served = requireNotNull(it.headers.getDate("Date")).time
                            val roads = if (url == BCN && !call.isCanceled()) barcelonaNetwork() else null
                            if (call.isCanceled()) null else decode(url, raw, System.currentTimeMillis(), served, roads)
                        }
                    }.getOrNull()
                    finished(code, snapshot)
                }
            })
        }
    }

    private fun complete(url: String, result: Snapshot?) {
        pending.remove(url)
        val now = System.currentTimeMillis()
        if (result == null || result.expires <= now) {
            retry[url] = now + MINUTE
        } else {
            // An empty refresh cannot erase a previous still-valid
            // measurement. The original, unextended expiry still applies.
            val previous = cache[url]
            if (result.observations == 0 && previous != null &&
                previous.observations > 0 && previous.expires > now) {
                retry[url] = minOf(now + MINUTE, previous.expires)
            } else cache[url] = result
            while (cache.size > 4) cache.remove(cache.keys.first())
        }
        for ((style, view) in views) if (view.url == url) publish(style, view, now)
        val current = cache[url]?.takeIf { it.expires > now }
        for (listener in listeners.remove(url).orEmpty()) listener.receive(current)
    }
}
