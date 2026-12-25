package de.nabil.priocar

import android.content.res.AssetManager
import android.graphics.Rect
import android.util.LruCache
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.zip.Inflater

internal fun mapRegionAsset(assets: AssetManager, name: String, max: Long): ByteBuffer =
    assets.openFd("landmarks/region/$name.pc3").use { asset ->
        require(asset.length in 20L..max)
        asset.createInputStream().use { input ->
            input.channel.map(FileChannel.MapMode.READ_ONLY, asset.startOffset, asset.length)
        }
    }

/** A sorted union of half-open spans on each row of a single MVT tile.
 * Measure only the portion of a RegionIterator rectangle covered by the new
 * models. Touching a wall or spanning an interior courtyard is not a match. */
internal class DistrictRows(buffer: ByteBuffer) {
    private val top = buffer.short.toInt()
    private val bottom = buffer.short.toInt()
    private val starts: IntArray
    private val xs: ShortArray
    val bytes get() = starts.size * 4 + xs.size * 2

    init {
        require(top in -1024..5119 && bottom in top + 1..5120)
        starts = IntArray(bottom - top + 1)
        for (i in 1 until starts.size) {
            val n = buffer.short.toInt()
            require(n in 0..3072)
            starts[i] = starts[i - 1] + n * 2
        }
        require(starts.last() * 2 == buffer.remaining())
        xs = ShortArray(starts.last())
        buffer.asShortBuffer().get(xs)
        for (line in 1 until starts.size) {
            var last = -1025
            for (i in starts[line - 1] until starts[line] step 2) {
                val left = xs[i].toInt()
                val right = xs[i + 1].toInt()
                require(last < left && left < right && right <= 5120)
                last = right
            }
        }
    }

    fun overlap(rect: Rect): Int {
        var sum = 0
        for (line in maxOf(rect.top, top) until minOf(rect.bottom, bottom)) {
            var i = starts[line - top]
            val end = starts[line - top + 1]
            // Find the first span whose right edge passes this rectangle.
            var hi = end
            while (i < hi) {
                val mid = (i + hi) / 2 and -2
                if (xs[mid + 1] <= rect.left) i = mid + 2 else hi = mid
            }
            while (i < end && xs[i] < rect.right) {
                sum += minOf(rect.right, xs[i + 1].toInt()) - maxOf(rect.left, xs[i].toInt())
                i += 2
            }
        }
        return sum
    }
}

/** Only the directory is decoded on initialisation. Tile payloads stay
 * file-backed until the HTTP worker needs that z/x/y, including offline. */
internal class DistrictCoverage private constructor(private val data: ByteBuffer) {
    private data class Slice(val offset: Int, val length: Int, val rawSize: Int)
    private val entries = mutableMapOf<String, Slice>()
    private val cache = object : LruCache<String, DistrictRows>(4 * 1024 * 1024) {
        override fun sizeOf(key: String, value: DistrictRows) = value.bytes
    }

    init {
        val src = data.duplicate()
        val signature = ByteArray(8).also { src.get(it) }
        val count = src.int
        require(signature.decodeToString() == "PRIOHM01" && count in 1..4096)
        require(src.int == src.limit() && src.int == CityLandmarks.REGION_BUILDINGS)
        var offset = 20 + count * 20
        repeat(count) {
            val z = src.short.toInt()
            val x = src.short.toInt()
            val y = src.short.toInt()
            require(z in 13..14 && x in 0 until (1 shl z) && y in 0 until (1 shl z))
            require(src.short.toInt() == 0)
            val slice = Slice(src.int, src.int, src.int)
            require(slice.offset == offset && slice.length in 1..MAX_TILE && slice.rawSize in 10..MAX_TILE)
            require(entries.put("$z/$x/$y.pbf", slice) == null)
            offset += slice.length
            require(offset <= src.limit())
        }
        require(offset == src.limit())
    }

    operator fun contains(key: String) = key in entries

    operator fun get(key: String): DistrictRows? {
        val slice = entries[key] ?: return null
        cache.get(key)?.let { return it }
        val packed = ByteArray(slice.length)
        data.duplicate().apply { position(slice.offset) }.get(packed)
        val raw = ByteArray(slice.rawSize)
        val inflater = Inflater()
        try {
            inflater.setInput(packed)
            require(inflater.inflate(raw) == raw.size && inflater.finished() && inflater.remaining == 0)
        } finally {
            inflater.end()
        }
        return DistrictRows(ByteBuffer.wrap(raw)).also { cache.put(key, it) }
    }

    companion object {
        private const val MAX_TILE = 2 * 1024 * 1024

        fun open(assets: AssetManager): DistrictCoverage =
            DistrictCoverage(mapRegionAsset(assets, "coverage", 88L * 1024 * 1024))
    }
}
