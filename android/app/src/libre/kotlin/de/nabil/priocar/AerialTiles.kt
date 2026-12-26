package de.nabil.priocar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Path
import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody

/** Ordinary interactive map requests only. MapLibre bounds concurrency on
 * the single virtual host. Never forward its request to another origin. */
internal object AerialTiles {
    private const val LIMIT = 2_000_000L
    private val network = OkHttpClient.Builder().callTimeout(6, TimeUnit.SECONDS)
        .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false).build()
    private val paused = ConcurrentHashMap<String, Long>()
    @Volatile private var index: AerialGrid? = null

    fun grid(context: Context): AerialGrid = index ?: synchronized(this) {
        index ?: AerialGrid(context.assets.open("aerial-v1.bin")).also { index = it }
    }

    private data class Image(val bytes: ByteArray, val ttl: Int)
    private val header = byteArrayOf(-119, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
        0, 0, 2, 0, 0, 0, 2, 0)
    private val end = byteArrayOf(0, 0, 0, 0, 73, 69, 78, 68, -82, 66, 96, -126)

    // Reject oversized dimensions, WMS error documents and truncated responses
    // before bitmap allocation or delivery to the renderer.
    internal fun png(bytes: ByteArray) = bytes.size in 45..LIMIT.toInt() &&
        header.indices.all { bytes[it] == header[it] } &&
        end.indices.all { bytes[bytes.size - end.size + it] == end[it] }

    private fun load(provider: AerialProvider, tile: AerialTile,
                     capture: (String, ByteArray) -> Unit): Image? {
        val url = provider.image(tile)
        val request = Request.Builder().url(url).header("Accept", "image/png")
            .header("User-Agent", "PrioCar/Android (de.nabil.priocar)").build()
        val host = request.url.host
        if ((paused[host] ?: 0L) > SystemClock.elapsedRealtime()) return null
        try {
            network.newCall(request).execute().use { response ->
                if (response.code == 429 || response.code == 503) {
                    val delay = response.header("Retry-After")?.toLongOrNull()?.coerceIn(0, 86400)?.times(1000)
                        ?: ((response.headers.getDate("Retry-After")?.time ?: 0L) -
                            System.currentTimeMillis()).coerceIn(0L, 86400000L)
                    paused[host] = SystemClock.elapsedRealtime() + maxOf(30_000L, delay)
                    return null
                }
                if (response.code != 200 ||
                    response.header("Content-Type")?.substringBefore(';')?.trim() != "image/png") return null
                val bytes = response.peekBody(LIMIT + 1).bytes()
                if (!png(bytes)) return null
                val policy = response.cacheControl
                val ttl = when {
                    policy.noCache || policy.noStore -> 0
                    policy.maxAgeSeconds >= 0 -> minOf(86400, policy.maxAgeSeconds)
                    response.header("Expires") != null -> {
                        val until = response.headers.getDate("Expires")?.time ?: 0L
                        ((until - System.currentTimeMillis()) / 1000).coerceIn(0, 86400).toInt()
                    }
                    else -> 3600
                }
                // The Hamburg roof sampler has a small, independent disk
                // cache. Never retain a tile against the upstream policy.
                if (ttl > 0 && provider.layer == "dop_zeitreihe_unbelaubt") {
                    capture(url, bytes)
                }
                return Image(bytes, ttl)
            }
        } catch (_: IOException) {
            paused[host] = SystemClock.elapsedRealtime() + 5000
            return null
        }
    }

    internal fun mosaic(parts: List<Pair<AerialGrid.Piece, ByteArray>>): ByteArray? {
        if (parts.isEmpty()) return null
        if (parts.size == 1 && parts[0].first.paths.isEmpty()) return parts[0].second
        val bitmap = Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(bitmap)
            var painted = false
            for ((part, bytes) in parts) {
                val image = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: continue
                try {
                    val mask = Path().apply {
                        fillType = Path.FillType.EVEN_ODD
                        for (ring in part.paths) {
                            moveTo(ring[0], ring[1])
                            for (i in 2 until ring.size step 2) lineTo(ring[i], ring[i + 1])
                            close()
                        }
                    }
                    canvas.save()
                    if (!mask.isEmpty) canvas.clipPath(mask)
                    canvas.drawBitmap(image, 0f, 0f, null)
                    canvas.restore()
                    painted = true
                } finally {
                    image.recycle()
                }
            }
            if (!painted) return null
            val out = ByteArrayOutputStream()
            return if (bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) out.toByteArray() else null
        } finally {
            bitmap.recycle()
        }
    }

    internal fun reply(request: Request, bytes: ByteArray? = null, ttl: Int = 0): Response {
        val result = Response.Builder().request(request).protocol(Protocol.HTTP_1_1)
            .header("Cache-Control", if (ttl > 0) "private, max-age=$ttl" else "private, no-store")
        return if (bytes == null) result.code(204).message("No Content")
            .body(ByteArray(0).toResponseBody()).build()
        else result.code(200).message("OK").header("Content-Type", "image/png")
            .body(bytes.toResponseBody("image/png".toMediaType())).build()
    }

    fun serve(chain: Interceptor.Chain, context: Context, capture: (String, ByteArray) -> Unit,
              online: () -> Boolean): Response {
        val local = chain.request()
        val url = local.url
        if (!url.isHttps || url.host != AerialTile.HOST || url.port != 443 ||
            url.encodedQuery != null || local.method != "GET") return reply(local)
        val tile = AerialTile.parse(url.encodedPath) ?: return reply(local)
        return try {
            val pieces = grid(context).select(tile)
            if (pieces.isEmpty()) return reply(local, ttl = 86400)
            val images = mutableListOf<Pair<AerialGrid.Piece, ByteArray>>()
            var ttl = 86400
            for (piece in pieces) {
                if (chain.call().isCanceled() || !online()) return reply(local)
                val image = load(AerialProvider.sources.getValue(piece.code), tile, capture)
                if (image == null) {
                    ttl = 0
                } else {
                    ttl = minOf(ttl, image.ttl)
                    images.add(piece to image.bytes)
                }
            }
            if (chain.call().isCanceled()) return reply(local)
            reply(local, mosaic(images), ttl)
        } catch (_: Exception) {
            // Keep the overview imagery visible if the index cannot be read.
            reply(local)
        }
    }
}
