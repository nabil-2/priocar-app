package de.nabil.priocar

import android.content.Context
import android.os.SystemClock
import java.util.WeakHashMap
import java.util.concurrent.TimeUnit
import okhttp3.HttpUrl
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okhttp3.MediaType.Companion.toMediaType
import org.json.JSONArray
import org.json.JSONObject
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.layers.RasterLayer
import org.maplibre.android.style.sources.RasterSource
import org.maplibre.android.style.sources.TileSet

/** Only synthetic tile URLs reach MapLibre. The separate HTTP client has no
 * disk cache, interceptors, cookies, automatic retries or redirects. */
internal object TomTomFlow {
    const val HOST = "traffic.priocar.invalid"
    private const val ID = "tomtom-flow"
    private const val TEMPLATE = "https://$HOST/{z}/{x}/{y}.png"
    private const val CREDIT = "© TomTom"
    private const val MIN = 9
    private const val MAX = 17
    private const val SIZE = 512
    private const val REFRESH = 180_000L
    private const val MAX_BODY = 1_500_000L
    private val path = Regex("/([1-9][0-9]?)/(0|[1-9][0-9]{0,5})/(0|[1-9][0-9]{0,5})\\.png")
    private val network by lazy {
        OkHttpClient.Builder().followRedirects(false).followSslRedirects(false)
            .retryOnConnectionFailure(false).callTimeout(9, TimeUnit.SECONDS).build()
    }

    private data class Display(val epoch: Long, val next: Long, val opacity: Float)
    private val displays = WeakHashMap<Style, Display>()
    @Volatile private var epoch = 0L
    private var problem: String? = null
    private var retryAt = 0L

    @Synchronized fun issue(): String? = problem

    @Synchronized fun reset() {
        epoch++
        problem = null
        retryAt = 0L
    }

    private fun opacity(night: Boolean) = if (night) .78f else .89f

    fun apply(json: String, night: Boolean): String {
        val style = JSONObject(json)
        val sources = style.getJSONObject("sources")
        if (sources.has(ID)) return json
        sources.put(ID, JSONObject().put("type", "raster").put("tileSize", SIZE)
            .put("tiles", JSONArray().put(TEMPLATE)).put("attribution", CREDIT).put("volatile", true)
            .put("minzoom", MIN).put("maxzoom", MAX))
        val layer = JSONObject().put("id", ID).put("source", ID).put("type", "raster")
            .put("minzoom", MIN).put("paint", JSONObject().put("raster-opacity", opacity(night).toDouble())
                .put("raster-fade-duration", 0))
        val layers = style.getJSONArray("layers")
        val ordered = JSONArray()
        var inserted = false
        for (i in 0 until layers.length()) {
            val item = layers.getJSONObject(i)
            if (!inserted && item.optString("id") in setOf("alternatives", "route-border")) {
                ordered.put(layer)
                inserted = true
            }
            ordered.put(item)
        }
        if (!inserted) ordered.put(layer)
        return style.put("layers", ordered).toString()
    }

    // Keep this source out of the offline database. We replace it on the
    // visible-map timer instead of polling each tile independently at max-age=0.
    private fun configure(source: RasterSource) {
        source.setVolatile(true)
        source.setPrefetchZoomDelta(0)
        source.setMinimumTileUpdateInterval(REFRESH * 2)
    }

    // Main thread, from the existing visible-map traffic timer. Replacing just
    // this source drops stale pixels, including if the next request fails.
    fun refresh(style: Style) {
        if (!style.isFullyLoaded) return
        val now = SystemClock.elapsedRealtime()
        val previous = displays[style]
        if (previous == null) {
            val overlay = style.getLayerAs<RasterLayer>(ID) ?: return
            configure(style.getSourceAs<RasterSource>(ID) ?: return)
            displays[style] = Display(epoch, now + REFRESH, overlay.rasterOpacity.value ?: opacity(false))
            return
        }
        if (previous.epoch == epoch && now < previous.next) return
        displays[style] = previous.copy(epoch = epoch, next = now + REFRESH)
        runCatching {
            style.removeLayer(ID)
            style.removeSource(ID)
            val tiles = TileSet("2.2.0", TEMPLATE).apply {
                setMinZoom(MIN.toFloat())
                setMaxZoom(MAX.toFloat())
                attribution = CREDIT
            }
            style.addSource(RasterSource(ID, tiles, SIZE).also(::configure))
            val overlay = RasterLayer(ID, ID).withProperties(
                rasterOpacity(previous.opacity), rasterFadeDuration(0f))
            overlay.minZoom = MIN.toFloat()
            val anchor = if (style.getLayer("alternatives") != null) "alternatives" else "route-border"
            style.addLayerBelow(overlay, anchor)
        }
    }

    internal fun tile(url: HttpUrl): String? {
        if (!url.isHttps || url.host != HOST || url.port != 443 || url.username.isNotEmpty() ||
            url.password.isNotEmpty() || url.query != null || url.fragment != null) return null
        val (z, x, y) = path.matchEntire(url.encodedPath)?.destructured ?: return null
        val zoom = z.toInt().takeIf { it in MIN..MAX } ?: return null
        val side = 1 shl zoom
        if (x.toInt() >= side || y.toInt() >= side) return null
        return "$z/$x/$y.png"
    }

    internal fun failure(code: Int): String? = when (code) {
        200, 204 -> null
        401, 403 -> "key"
        429 -> "quota"
        else -> "offline"
    }

    @Synchronized private fun available(stamp: Long) =
        stamp == epoch && SystemClock.elapsedRealtime() >= retryAt

    @Synchronized private fun record(stamp: Long, code: Int, delay: Long = 0L) {
        // A concurrent success must not erase a rejection or bypass Retry-After.
        if (stamp != epoch || problem == "key") return
        val now = SystemClock.elapsedRealtime()
        val reason = failure(code)
        if (now < retryAt && reason != "key" && reason != "quota") return
        problem = reason
        retryAt = when (reason) {
            "key" -> Long.MAX_VALUE
            "quota" -> maxOf(retryAt, now + maxOf(60_000L, delay))
            "offline" -> now + maxOf(15_000L, delay)
            else -> 0L
        }
    }

    internal fun retryDelay(response: Response, now: Long): Long {
        val seconds = response.header("Retry-After")?.toLongOrNull()
        if (seconds != null) return seconds.coerceIn(0L, 86_400L) * 1000L
        val at = response.headers.getDate("Retry-After")?.time ?: return 0L
        return (at - now).coerceIn(0L, 86_400_000L)
    }

    // Build an entirely new response without exposing upstream headers, URL,
    // error pages, exceptions, networkResponse or redirect targets to MapLibre.
    internal fun reply(request: Request, bytes: ByteArray? = null): Response {
        val result = Response.Builder().request(request).protocol(Protocol.HTTP_1_1)
            .header("Cache-Control", "private, no-store, no-cache, max-age=0, must-revalidate")
        return if (bytes == null) result.code(204).message("No Content")
            .body(ByteArray(0).toResponseBody()).build()
        else result.code(200).message("OK").header("Content-Type", "image/png")
            .body(bytes.toResponseBody("image/png".toMediaType())).build()
    }

    internal fun png(bytes: ByteArray): Boolean {
        if (bytes.size !in 33..MAX_BODY.toInt()) return false
        val prefix = byteArrayOf(-119, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
            0, 0, 2, 0, 0, 0, 2, 0)
        return prefix.indices.all { bytes[it] == prefix[it] }
    }

    fun serve(chain: Interceptor.Chain, context: Context): Response {
        val local = chain.request()
        val coordinate = tile(local.url) ?: return reply(local)
        val stamp = epoch
        if (local.method != "GET" || !available(stamp) || chain.call().isCanceled()) return reply(local)
        return try {
            val key = TrafficKey.read(context)?.takeIf { it.isNotBlank() } ?: return reply(local)
            if (!available(stamp) || chain.call().isCanceled()) return reply(local)
            val url = HttpUrl.Builder().scheme("https").host("api.tomtom.com")
                .addPathSegments("traffic/map/4/tile/flow/relative/$coordinate")
                .addQueryParameter("tileSize", SIZE.toString()).addQueryParameter("key", key).build()
            val remote = Request.Builder().url(url).header("Accept", "image/png").build()
            network.newCall(remote).execute().use { response ->
                if (stamp != epoch || chain.call().isCanceled()) return reply(local)
                if (response.code != 200) {
                    record(stamp, response.code, retryDelay(response, System.currentTimeMillis()))
                    return reply(local)
                }
                val bytes = response.peekBody(MAX_BODY + 1).bytes()
                if (response.header("Content-Type")?.substringBefore(';')?.trim() != "image/png" || !png(bytes)) {
                    record(stamp, 502)
                    return reply(local)
                }
                record(stamp, 200)
                if (available(stamp)) reply(local, bytes) else reply(local)
            }
        } catch (_: Exception) {
            if (!chain.call().isCanceled()) record(stamp, 503)
            reply(local)
        }
    }
}
