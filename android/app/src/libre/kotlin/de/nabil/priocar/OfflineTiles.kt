package de.nabil.priocar

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.json.JSONObject
import org.maplibre.android.MapLibre
import org.maplibre.android.module.http.HttpRequestUtil
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.time.LocalDate
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.concurrent.Callable
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.GZIPInputStream
import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.tan

/** OpenFreeMap / OpenMapTiles, data © OpenStreetMap contributors.
 * Standard builds enforce the public limits, including actual transferred bytes.
 * Larger selections require the separately authorized build variant.
 * https://openfreemap.org/tos/ */
internal object OfflineTiles {
    private const val HOST = "tiles.openfreemap.org"
    private const val ORIGIN = "https://$HOST/"
    private const val APP = "PrioCar/Android (de.nabil.priocar)"
    const val TOUR_CACHE = "priocar_landmarks=3"
    // Full has new footprint masks. Do not reuse tiles processed for the 50k pack.
    const val LANDMARK_CACHE = "priocar_landmarks=5"
    private const val DB = "tiles.db"
    private const val MAX_BYTES = 50_000_000L
    private const val MAX_REQUESTS = 3000
    private const val LARGE = "Gebiet zu groß. Bitte kleiner wählen (max. 50 MB und 3.000 Kacheln)."
    private const val MAX_DECODED = 16 * 1024 * 1024
    private val source = Regex("""planet/[a-zA-Z0-9_-]+/\{z\}/\{x\}/\{y\}\.pbf""")
    private val resource = Regex("""planet/[a-zA-Z0-9_-]+/([0-9]+/[0-9]+/[0-9]+\.pbf)""")
    private val lock = Any()

    private data class Item(
        val key: String, val size: Long, val z: Int = -1, val x: Int = 0, val y: Int = 0
    )

    private fun plan(
        south: Double, west: Double, north: Double, east: Double, bulk: Boolean = BuildConfig.OPENFREEMAP_BULK
    ): List<Item> {
        require(south >= -85.05112878 && north <= 85.05112878 && south < north &&
            west >= -180.0 && east <= 180.0 && west < east) { "Ungültiger Kartenausschnitt" }
        val items = mutableListOf(Item("planet", 20_000))
        // Exact font stacks in road-style.json. Latin, Greek, Cyrillic and punctuation.
        for (face in listOf("Regular", "Bold")) {
            for (start in listOf(0, 256, 512, 768, 1024, 8192)) {
                val end = start + 255
                items.add(Item("fonts/Noto Sans $face/$start-$end.pbf", 52_000))
            }
        }
        val maximum = if (bulk) 60_000 + items.size else MAX_REQUESTS
        for (z in 0..TileNames.ZOOM) {
            val n = 1 shl z
            fun x(lon: Double) = floor((lon + 180) * n / 360).toInt().coerceIn(0, n - 1)
            fun y(lat: Double) = floor((1 - asinh(tan(Math.toRadians(lat))) / PI) * n / 2)
                .toInt().coerceIn(0, n - 1)
            val cols = x(west)..x(east)
            val rows = y(north)..y(south)
            require(items.size + cols.count().toLong() * rows.count() <= maximum) {
                if (bulk) "Gebiet zu groß. Bitte weiter hineinzoomen." else LARGE
            }
            // Approximate compressed sizes. Larger selections tend to include
            // more low-density tiles beyond the urban core.
            val count = cols.count() * rows.count()
            val size = when (z) {
                2, 3 -> 600_000L
                in 4..9 -> 220_000L
                in 10..13 -> if (count > 100) 55_000L + 3_500_000L / count else 90_000L
                14 -> when {
                    count > 1000 -> 40_000L + 33_000_000L / count
                    count > 200 -> 65_000L + 8_000_000L / count
                    else -> 105_000L
                }
                else -> 110_000L
            }
            for (col in cols) for (row in rows) {
                items.add(Item("$z/$col/$row.pbf", size, z, col, row))
            }
        }
        if (!bulk) require(items.sumOf { it.size } <= MAX_BYTES) { LARGE }
        return items
    }

    fun estimate(south: Double, west: Double, north: Double, east: Double): Long =
        plan(south, west, north, east).sumOf { it.size }

    private val downloader by lazy {
        OkHttpClient.Builder().callTimeout(25, TimeUnit.SECONDS)
            .followRedirects(false).followSslRedirects(false)
            .retryOnConnectionFailure(false).build()
    }

    private class TooLarge : IllegalArgumentException(LARGE)
    internal class RateLimited(val until: Long) : IOException("Kartendienst ausgelastet. Bitte später fortsetzen.")

    internal fun retryAt(header: String?, now: Long): Long {
        val delay = header?.trim()?.toLongOrNull()
        if (delay != null && delay >= 0) {
            return now + delay.coerceIn(1, (Long.MAX_VALUE - now) / 1000) * 1000
        }
        val date = try {
            header?.let { ZonedDateTime.parse(it.trim(), DateTimeFormatter.RFC_1123_DATE_TIME)
                .toInstant().toEpochMilli() }
        } catch (_: DateTimeParseException) {
            null
        }
        return date?.takeIf { it > now } ?: (now + 60_000L)
    }

    private fun InputStream.limited(limit: Long, onLimit: () -> Nothing): ByteArray {
        val out = ByteArrayOutputStream()
        val block = ByteArray(16384)
        while (true) {
            val n = read(block, 0, minOf(block.size.toLong(), limit + 1 - out.size()).toInt())
            if (n < 0) return out.toByteArray()
            if (n + out.size() > limit) onLimit()
            out.write(block, 0, n)
        }
    }

    private fun decode(bytes: ByteArray): ByteArray {
        if (bytes.size < 2 || bytes[0] != 0x1f.toByte() || bytes[1] != 0x8b.toByte()) {
            if (bytes.size > MAX_DECODED) throw IOException("Kartendaten zu groß")
            return bytes
        }
        return GZIPInputStream(bytes.inputStream()).use {
            it.limited(MAX_DECODED.toLong()) { throw IOException("Kartendaten zu groß") }
        }
    }

    internal fun recoverHeight(url: String): ByteArray? {
        if (TerrainCache.identifier(url) == null) return null
        return try { TerrainRepair.correct(url, decode(fetch(url, 512_000L))) } catch (_: TooLarge) { null }
    }

    private fun fetch(url: String, budget: Long): ByteArray {
        // Explicit encoding disables OkHttp's transparent decompression. Count
        // and store the bytes actually transferred, not expanded geometry.
        val request = Request.Builder().url(url)
            .header("User-Agent", APP).header("Accept-Encoding", "gzip").build()
        return downloader.newCall(request).execute().use { response ->
            if (response.code == 429 || response.code == 503 && response.header("Retry-After") != null) {
                throw RateLimited(retryAt(response.header("Retry-After"), System.currentTimeMillis()))
            }
            val body = response.body
            if (response.code != 200 || body == null || body.contentType()?.subtype == "html") {
                throw IOException("Kartendownload fehlgeschlagen (HTTP " + response.code + ")")
            }
            if (body.contentLength() > budget) throw TooLarge()
            body.byteStream().limited(minOf(budget, MAX_DECODED.toLong())) {
                if (budget <= MAX_DECODED) throw TooLarge()
                throw IOException("Kartendaten zu groß")
            }
        }
    }

    private fun release(bytes: ByteArray): String {
        val template = JSONObject(String(bytes, Charsets.UTF_8)).getJSONArray("tiles").getString(0)
        if (!template.startsWith(ORIGIN) || !source.matches(template.removePrefix(ORIGIN))) {
            throw IOException("Unbekannte Kartenquelle")
        }
        return template.substringBefore("{z}")
    }

    // A resumed download can span the release rollover. Use its pinned
    // TileJSON, never the active online revision or the device clock.
    private fun releaseDate(base: String): String? {
        val token = base.trimEnd('/').substringAfterLast('/').substringBefore('_')
        if (token.length != 8 || !token.startsWith("20")) return null
        return try {
            LocalDate.parse(token, DateTimeFormatter.BASIC_ISO_DATE).toString()
        } catch (_: DateTimeParseException) {
            null
        }
    }

    /** Also works for areas saved before the build-date sidecar was added. */
    fun sourceDate(dir: File): String? {
        val raw = fromRegion(dir) { read(it, "planet") } ?: return null
        return try {
            releaseDate(release(decode(raw)))
        } catch (_: IOException) {
            null
        } catch (_: org.json.JSONException) {
            null
        }
    }

    fun download(
        dir: File, south: Double, west: Double, north: Double, east: Double,
        progress: (Long, Long) -> Unit
    ) = populate(dir, south, west, north, east, load = ::fetch, progress = progress)

    // The test transport exercises exactly the same resume and indexing path.
    internal fun populate(
        dir: File, south: Double, west: Double, north: Double, east: Double,
        bulk: Boolean = BuildConfig.OPENFREEMAP_BULK,
        load: (String, Long) -> ByteArray, progress: (Long, Long) -> Unit
    ): Unit = synchronized(lock) {
        val items = plan(south, west, north, east, bulk)
        val blocked = File(dir, "oversize")
        require(bulk || !blocked.exists()) { LARGE }
        if (!dir.isDirectory && !dir.mkdirs()) throw IOException("Kein Kartenspeicher verfügbar")
        val pause = File(dir, "retry-after")
        if (pause.isFile) {
            val until = pause.readText().trim().toLongOrNull()
            if (until != null && until > System.currentTimeMillis()) throw RateLimited(until)
            pause.delete()
        }
        SQLiteDatabase.openOrCreateDatabase(File(dir, DB), null).use { db ->
            if (bulk) db.enableWriteAheadLogging()
            val sizes = initialize(db)
            var done = sizes.values.sum()
            val pending = items.filterNot { it.key in sizes }
            var left = pending.sumOf { it.size }
            fun report() = progress(done, if (bulk) done + left else minOf(MAX_BYTES, done + left))
            report()
            // The first committed item pins a release. Never mix revisions on resume.
            var base = read(db, "planet")?.let { release(decode(it)) }
            fun store(item: Item, raw: ByteArray) {
                if (!bulk && done + raw.size > MAX_BYTES) throw TooLarge()
                val bytes = decode(raw)
                if (item.key == "planet") base = release(bytes)
                if (item.z < 0 && bytes.isEmpty()) throw IOException("Leere Kartendaten")
                save(db, item, raw, bytes) { lat, lon ->
                    lat in south..north && lon in west..east
                }
                done += raw.size
                left -= item.size
            }

            val workers = if (bulk && pending.size > 1) Executors.newFixedThreadPool(2) else null
            try {
                var cursor = 0
                while (cursor < pending.size) {
                    // In authorized builds a whole selection is one job. Each logical
                    // batch ends at 3,000 resources or about 50 MB of wire payload.
                    val start = done
                    val end = minOf(cursor + MAX_REQUESTS, pending.size)
                    while (cursor < end && done - start < MAX_BYTES) {
                        val item = pending[cursor]
                        if (workers == null || item.key == "planet" || cursor + 1 == end) {
                            val budget = if (bulk) MAX_BYTES else MAX_BYTES - done
                            if (budget <= 0) throw TooLarge()
                            val url = (if (item.z < 0) ORIGIN else checkNotNull(base)) + item.key
                            store(item, load(url, budget))
                            cursor++
                        } else {
                            val pair = pending.subList(cursor, cursor + 2)
                            val jobs = pair.map { part ->
                                val url = (if (part.z < 0) ORIGIN else checkNotNull(base)) + part.key
                                Callable { load(url, MAX_BYTES) }
                            }
                            // Store a successful sibling even if its peer failed.
                            // Network operations never hold a SQLite transaction.
                            var failed: Throwable? = null
                            workers.invokeAll(jobs).forEachIndexed { index, future ->
                                try {
                                    store(pair[index], future.get())
                                } catch (e: ExecutionException) {
                                    val reason = e.cause ?: e
                                    val until = (failed as? RateLimited)?.until ?: 0L
                                    if (failed == null || reason is RateLimited && reason.until > until) {
                                        failed = reason
                                    }
                                }
                            }
                            failed?.let { throw it }
                            cursor += 2
                        }
                        report()
                    }
                }
            } catch (e: TooLarge) {
                if (!bulk) blocked.createNewFile()
                throw e
            } catch (e: RateLimited) {
                pause.writeText(e.until.toString())
                throw e
            } finally {
                workers?.shutdownNow()
            }
            val date = base?.let(::releaseDate)
            val stamp = File(dir, "build-date")
            if (date != null) stamp.writeText(date) else stamp.delete()
        }
    }

    private fun initialize(db: SQLiteDatabase): Map<String, Long> {
        db.execSQL("CREATE TABLE IF NOT EXISTS tiles(k TEXT,part INTEGER,data BLOB," +
            "PRIMARY KEY(k,part)) WITHOUT ROWID")
        db.execSQL("CREATE VIRTUAL TABLE IF NOT EXISTS places USING fts4(" +
            "words,name,lat,lon,road,notindexed=name,notindexed=lat,notindexed=lon,notindexed=road)")
        // Resume from a compact catalogue without rereading gigabytes of blobs.
        db.execSQL("CREATE TABLE IF NOT EXISTS completed(k TEXT PRIMARY KEY,bytes INTEGER) WITHOUT ROWID")
        if (db.version < 1) {
            db.execSQL("INSERT OR IGNORE INTO completed SELECT k,sum(length(data)) FROM tiles GROUP BY k")
            db.version = 1
        }
        val sizes = hashMapOf<String, Long>()
        db.rawQuery("SELECT k,bytes FROM completed", null).use { rows ->
            while (rows.moveToNext()) sizes[rows.getString(0)] = rows.getLong(1)
        }
        return sizes
    }

    private fun save(
        db: SQLiteDatabase, item: Item, raw: ByteArray, bytes: ByteArray,
        selected: (Double, Double) -> Boolean
    ) {
        db.beginTransaction()
        try {
            // Keep each blob below Android's CursorWindow size, even in dense cities.
            var start = 0
            do {
                val end = minOf(start + 512 * 1024, raw.size)
                db.execSQL("INSERT INTO tiles VALUES(?,?,?)",
                    arrayOf(item.key, start, raw.copyOfRange(start, end)))
                start = end
            } while (start < raw.size)
            if (item.z == TileNames.ZOOM) {
                db.compileStatement("INSERT INTO places VALUES(?,?,?,?,?)").use { insert ->
                    TileNames.read(bytes, item.x, item.y, selected) { name, lat, lon, road ->
                        val words = TileNames.words(name)
                        if (words.isNotEmpty()) {
                            insert.bindString(1, words)
                            insert.bindString(2, name)
                            insert.bindDouble(3, lat)
                            insert.bindDouble(4, lon)
                            insert.bindLong(5, if (road) 1 else 0)
                            insert.executeInsert()
                        }
                    }
                }
            }
            db.execSQL("INSERT INTO completed VALUES(?,?)", arrayOf<Any>(item.key, raw.size))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun read(db: SQLiteDatabase, key: String): ByteArray? {
        db.rawQuery("SELECT data FROM tiles WHERE k=? ORDER BY part", arrayOf(key)).use { rows ->
            if (!rows.moveToFirst()) return null
            val first = rows.getBlob(0)
            if (rows.isLast) return first
            val out = ByteArrayOutputStream()
            out.write(first)
            while (rows.moveToNext()) out.write(rows.getBlob(0))
            return out.toByteArray()
        }
    }

    private inline fun <T> fromRegion(dir: File, operation: (SQLiteDatabase) -> T): T? {
        val file = File(dir, DB)
        if (!file.isFile) return null
        return try {
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use(operation)
        } catch (_: SQLiteException) {
            // A region may be removed while a search or a map request is in flight.
            null
        }
    }

    private data class Match(
        val name: String, val lat: Double, val lon: Double, val road: Boolean,
        val words: String, val rank: Int, val distance: Double
    )

    fun search(
        dirs: List<File>, query: String, lat: Double?, lon: Double?
    ): List<Map<String, Any>> {
        val terms = TileNames.words(query.take(120))
        if (terms.length < 2) return emptyList()
        val expression = terms.split(' ').take(12).joinToString(" ") { "$it*" }
        val originLat = lat?.takeIf { it in -90.0..90.0 }
        val originLon = lon?.takeIf { it in -180.0..180.0 }
        val proximity = if (originLat != null && originLon != null) {
            val scale = cos(Math.toRadians(originLat))
            "(lat - $originLat)*(lat - $originLat) + " +
                "(lon - $originLon)*(lon - $originLon)*$scale*$scale"
        } else "0.0"
        val sql = "SELECT name,lat,lon,road,words, " +
            "CASE WHEN words=? THEN 0 WHEN words LIKE ? THEN 1 ELSE 2 END AS priority, " +
            "$proximity AS distance FROM places WHERE words MATCH ? " +
            "ORDER BY priority, distance, length(words) LIMIT 80"
        val matches = mutableListOf<Match>()
        for (dir in dirs) {
            fromRegion(dir) { db ->
                db.rawQuery(sql, arrayOf(terms, "$terms%", expression)).use { rows ->
                    while (rows.moveToNext()) {
                        matches.add(Match(rows.getString(0), rows.getDouble(1), rows.getDouble(2),
                            rows.getInt(3) != 0, rows.getString(4), rows.getInt(5), rows.getDouble(6)))
                    }
                }
            }
        }
        matches.sortWith(compareBy<Match>({ it.rank }, { it.distance }, { it.words.length }, { it.words }))
        val best = mutableListOf<Match>()
        for (m in matches) {
            // Adjacent tiles and multiple entrance nodes often label one
            // station repeatedly. Keep its best hit, but preserve distant namesakes.
            if (best.any { previous ->
                    if (previous.words != m.words) return@any false
                    val radius = if (previous.road && m.road) 2500.0 else 120.0
                    val dy = (previous.lat - m.lat) * 111_320
                    val dx = (previous.lon - m.lon) * 111_320 * cos(Math.toRadians(m.lat))
                    dx * dx + dy * dy <= radius * radius
                }) continue
            best.add(m)
            if (best.size == 10) break
        }
        return best.map { mapOf("name" to it.name, "lat" to it.lat, "lon" to it.lon) }
    }

    @Volatile private var regions: List<File> = emptyList()
    @Volatile private var ready = false

    fun installed(dirs: List<File>) {
        regions = dirs.toList()
        if (ready) Handler(Looper.getMainLooper()).post { connectivity() }
    }

    // Called after MapLibre.getInstance, before constructing either the phone or
    // Android Auto MapView. Otherwise native code skips HTTP entirely in airplane mode.
    fun prepareMap(context: Context) {
        if (ready) return
        TerrainGrid.prepare(context.applicationContext)
        PhotoRoofs.prepare(context.applicationContext)
        val app = context.applicationContext
        val landmarks = lazy {
            runCatching {
                LandmarkTiles(app.assets.open("landmarks/coverage.bin"), CityLandmarks.coverage(app.assets))
            }.getOrNull()
        }
        val client = OkHttpClient.Builder().addInterceptor { serve(it, app, landmarks) }
            .build()
        client.dispatcher.maxRequestsPerHost = if (BuildConfig.OPENFREEMAP_BULK) 2 else 3
        HttpRequestUtil.setOkHttpClient(client)
        ready = true
        connectivity()
    }

    private fun connectivity() {
        MapLibre.setConnected(if (regions.isEmpty()) null else true)
    }

    private fun connected(context: Context): Boolean {
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return false
        return cm.getNetworkCapabilities(cm.activeNetwork)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
    }

    private fun serve(chain: Interceptor.Chain, context: Context, landmarks: Lazy<LandmarkTiles?>): Response {
        val request = chain.request()
        val url = request.url
        if (url.host == TomTomFlow.HOST) return TomTomFlow.serve(chain, context)
        if (url.isHttps && url.host == "s3.amazonaws.com" &&
            url.encodedPath.startsWith("/elevation-tiles-prod/terrarium/")) {
            // A 304 validates MapLibre's native tile, but carries no height
            // data for the relief mesh. Ask for the PNG on that same request
            // if our independently evictable elevation cache lost its copy.
            val tile = request.newBuilder().header("User-Agent", APP)
            if (url.encodedQuery == TerrainRepair.VERSION) tile.url(url.newBuilder().query(null).build())
            if (!TerrainGrid.contains(url.toString())) {
                tile.removeHeader("If-None-Match").removeHeader("If-Modified-Since")
            }
            val response = chain.proceed(tile.build())
            if (response.isSuccessful) {
                runCatching {
                    val original = response.peekBody(512_000L).bytes()
                    val data = TerrainRepair.correct(url.toString(), original)
                    TerrainGrid.capture(url.toString(), data)
                    if (data !== original) {
                        val updated = response.newBuilder()
                            .removeHeader("Content-Encoding").removeHeader("Content-Length")
                            .body(data.toResponseBody(response.body?.contentType())).build()
                        response.close()
                        return updated
                    }
                }
            }
            return response
        }
        if (url.isHttps && url.host == "geodienste.hamburg.de" && url.encodedPath == "/wms_dop_zeitreihe_unbelaubt") {
            val response = chain.proceed(request.newBuilder().header("User-Agent", APP).build())
            if (response.isSuccessful && response.header("Content-Type")?.startsWith("image/") == true) {
                runCatching { PhotoRoofs.capture(url.toString(), response.peekBody(2_000_000L).bytes()) }
            }
            return response
        }
        if (!url.isHttps || url.host != HOST) return chain.proceed(request)
        val namespaced = url.encodedQuery == LANDMARK_CACHE || url.encodedQuery == TOUR_CACHE
        val path = url.pathSegments.joinToString("/")
        val online = request.newBuilder().header("User-Agent", APP).apply {
            if (namespaced) url(request.url.newBuilder().query(null).build())
        }.build()
        val response = streets(chain, context, online, path)
        if (!namespaced || response.code != 200) return response
        return landmarkResponse(path, response, landmarks, url.encodedQuery!!)
    }

    private fun versionedTileJson(data: ByteArray, version: String): ByteArray {
        val json = JSONObject(data.toString(Charsets.UTF_8))
        val templates = json.getJSONArray("tiles")
        for (i in 0 until templates.length()) {
            val template = templates.getString(i)
            if (template.startsWith(ORIGIN) && source.matches(template.removePrefix(ORIGIN))) {
                templates.put(i, "$template?$version")
            }
        }
        return json.toString().toByteArray()
    }

    // MapLibre stores the decoded response against the versioned URL. The
    // regional SQLite copy stays byte-for-byte identical to the download.
    internal fun landmarkResponse(path: String, response: Response, landmarks: Lazy<LandmarkTiles?>,
                                  version: String = LANDMARK_CACHE): Response {
        val key = resource.matchEntire(path)?.groupValues?.get(1)
        if (path != "planet" && key == null) return response
        val masks = if (key == null) null else landmarks.value
        if (key != null && (masks == null || key !in masks)) return response
        return try {
            val data = decode(response.peekBody(MAX_DECODED + 1L).bytes())
            val result = if (key == null || masks == null) versionedTileJson(data, version)
                else masks.apply(key, data, version == LANDMARK_CACHE)
            if (result === data) return response
            val updated = response.newBuilder()
                .removeHeader("Content-Encoding").removeHeader("Content-Length")
                .body(result.toResponseBody(response.body?.contentType())).build()
            response.close()
            updated
        } catch (_: Exception) {
            // An unsupported tile must still be readable by the map renderer.
            response
        }
    }

    private fun streets(chain: Interceptor.Chain, context: Context, online: Request, path: String): Response {
        val areas = regions
        fun network() = if (resource.matches(path)) NetworkProbe.online(chain, online)
            else chain.proceed(online)
        if (areas.isEmpty()) return network()
        // Keep live release discovery online, so roaming outside an old
        // download still works. Map requests within it match by z/x/y.
        if (path == "planet" && connected(context)) {
            try {
                val response = chain.proceed(online)
                if (response.isSuccessful || response.code == 304) return response
                response.close()
            } catch (_: IOException) {
                // A validated network can still be unable to reach the tile server.
            }
        }

        val bytes = localBytes(areas, path) ?: return network()
        val mime = if (path == "planet") "application/json" else "application/x-protobuf"
        return Response.Builder().request(online).protocol(Protocol.HTTP_1_1)
            .code(200).message("OK").header("Cache-Control", "no-store")
            .body(bytes.toResponseBody(mime.toMediaType())).build()
    }

    internal fun localBytes(areas: List<File>, path: String): ByteArray? {
        val key = when {
            path == "planet" || path.startsWith("fonts/") -> path
            else -> resource.matchEntire(path)?.groupValues?.get(1) ?: return null
        }
        for (dir in areas) {
            val raw = fromRegion(dir) { read(it, key) } ?: continue
            try {
                return decode(raw)
            } catch (_: IOException) {
                continue
            }
        }
        return null
    }
}
