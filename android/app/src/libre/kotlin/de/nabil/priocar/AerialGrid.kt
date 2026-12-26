package de.nabil.priocar

import java.io.DataInputStream
import java.io.InputStream
import kotlin.math.*

/** Only this synthetic XYZ address reaches MapLibre. No coordinates of the
 * user, tokens, cookies or vector-tile query parameters enter a WMS URL. */
internal data class AerialTile(val z: Int, val x: Int, val y: Int) {
    companion object {
        const val HOST = "aerial.priocar.invalid"
        const val TEMPLATE = "https://$HOST/dop1/{z}/{x}/{y}.png"
        const val MIN = 14
        const val MAX = 18
        private val path = Regex("/dop1/([0-9]{2})/([0-9]{1,6})/([0-9]{1,6})\\.png")
        fun parse(value: String): AerialTile? {
            val (zs, xs, ys) = path.matchEntire(value)?.destructured ?: return null
            val z = zs.toInt()
            val x = xs.toInt()
            val y = ys.toInt()
            if (z !in MIN..MAX || x >= 1 shl z || y >= 1 shl z) return null
            return AerialTile(z, x, y)
        }
    }

    val bounds: String get() {
        val half = 20037508.342789244
        val size = half * 2 / (1 shl z)
        return listOf(x * size - half, half - (y + 1) * size,
            (x + 1) * size - half, half - y * size).joinToString(",")
    }
}

/** VG250-EW land polygons, pre-cut at zoom 9. Each ring uses local fixed
 * point coordinates. Interior tiles need neither bitmap decoding nor a mask.
 * Clipping also excludes enclaves and other holes fully covering a tile. */
internal class AerialGrid(input: InputStream) {
    private data class Region(val code: String, val rings: List<IntArray>)
    data class Piece(val code: String, val area: Double, val paths: List<FloatArray>)
    private val cells = HashMap<Int, List<Region>>()

    init {
        DataInputStream(input.buffered()).use { data ->
            require(data.readInt() == 0x444f5031)
            repeat(data.readUnsignedShort().also { require(it in 1..1024) }) {
                val key = data.readUnsignedShort() * 512 + data.readUnsignedShort()
                cells[key] = List(data.readUnsignedByte()) {
                    val bytes = ByteArray(3)
                    data.readFully(bytes)
                    val code = String(bytes, Charsets.US_ASCII).trimEnd('\u0000')
                    require(code in AerialProvider.sources)
                    Region(code, List(data.readUnsignedShort()) {
                        IntArray(2 * data.readUnsignedShort()) { data.readUnsignedShort() }
                    })
                }
            }
            require(data.read() == -1)
        }
    }

    fun select(tile: AerialTile): List<Piece> {
        val shift = tile.z - 9
        val key = (tile.x shr shift) * 512 + (tile.y shr shift)
        val regions = cells[key] ?: return emptyList()
        val size = 32768 shr shift
        val left = (tile.x * size) and 32767
        val top = (tile.y * size) and 32767
        return regions.mapNotNull { region ->
            var area = 0.0
            val paths = mutableListOf<FloatArray>()
            for (ring in region.rings) {
                val path = clip(ring, left, top, size)
                if (path.size < 6) continue
                var last = path.size - 2
                for (i in path.indices step 2) {
                    area += path[last].toDouble() * path[i + 1] - path[i].toDouble() * path[last + 1]
                    last = i
                }
                paths.add(path)
            }
            val pixels = abs(area) / 2
            when {
                pixels < .5 -> null
                pixels >= 512 * 512 - .5 -> Piece(region.code, pixels, emptyList())
                else -> Piece(region.code, pixels, paths)
            }
        }.sortedByDescending { it.area }
    }

    // Sutherland-Hodgman in tile pixels. Preserve winding for holes.
    private fun clip(ring: IntArray, left: Int, top: Int, size: Int): FloatArray {
        var path = FloatArray(ring.size) { i ->
            (ring[i] - (if (i % 2 == 0) left else top)) * (512f / size)
        }
        for (edge in 0..3) {
            if (path.size < 6) break
            val axis = edge / 2
            val limit = if (edge % 2 == 0) 0f else 512f
            fun inside(at: Int) = if (limit == 0f) path[at + axis] >= 0f else path[at + axis] <= 512f
            val next = FloatArray(path.size * 2)
            var cursor = 0
            var last = path.size - 2
            for (i in path.indices step 2) {
                if (inside(last) != inside(i)) {
                    val t = (limit - path[last + axis]) / (path[i + axis] - path[last + axis])
                    val other = 1 - axis
                    next[cursor + axis] = limit
                    next[cursor + other] = path[last + other] + t * (path[i + other] - path[last + other])
                    cursor += 2
                }
                if (inside(i)) {
                    next[cursor++] = path[i]
                    next[cursor++] = path[i + 1]
                }
                last = i
            }
            path = next.copyOf(cursor)
        }
        return path
    }
}
