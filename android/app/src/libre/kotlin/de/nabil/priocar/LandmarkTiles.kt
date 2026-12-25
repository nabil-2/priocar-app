package de.nabil.priocar

import android.graphics.Path
import android.graphics.Region
import android.graphics.Rect
import android.graphics.RegionIterator
import de.nabil.priocar.TileNames.Proto
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.InputStream

/**
 * OpenFreeMap combines unrelated buildings of equal height in a single MVT
 * feature. An ID filter cannot separate the individual polygons. On affected
 * tiles, mark only the covered components hide_3d, keeping their 2D footprints.
 * Work happens on an OkHttp worker. No changes to downloaded files.
 */
internal class LandmarkTiles(stream: InputStream, private val districts: DistrictCoverage? = null) {
    private data class Mask(val tour: Region?, val district: DistrictRows?)
    private val masks = mutableMapOf<String, Region>()

    init {
        DataInputStream(stream.buffered()).use { input ->
            repeat(input.readUnsignedShort()) {
                val key = "${input.readUnsignedShort()}/${input.readUnsignedShort()}/${input.readUnsignedShort()}.pbf"
                val path = Path().apply { fillType = Path.FillType.EVEN_ODD }
                repeat(input.readUnsignedShort()) {
                    val count = input.readUnsignedShort()
                    path.moveTo(input.readShort().toFloat(), input.readShort().toFloat())
                    repeat(count - 1) { path.lineTo(input.readShort().toFloat(), input.readShort().toFloat()) }
                    path.close()
                }
                masks[key] = region(path)
            }
        }
    }

    operator fun contains(key: String) = masks.containsKey(key) || districts?.contains(key) == true

    private fun region(path: Path) = Region().apply { setPath(path, Region(-1024, -1024, 5120, 5120)) }

    private fun uncovered(region: Region, district: DistrictRows?): Int {
        val it = RegionIterator(region)
        val rect = Rect()
        var area = 0
        while (it.next(rect)) {
            area += rect.width() * rect.height() - (district?.overlap(rect) ?: 0)
        }
        return area
    }

    private fun covered(path: Path, mask: Mask, generalized: Boolean): Boolean {
        val polygon = region(path)
        if (polygon.isEmpty) return false
        val tour = mask.tour?.takeUnless { polygon.quickReject(it) }
        if (tour == null && mask.district == null) return false
        val total = uncovered(polygon, null)
        // Remove the tour first. Overlapping eaves must count only once.
        if (tour != null) polygon.op(tour, Region.Op.DIFFERENCE)
        val overlap = total - uncovered(polygon, mask.district)
        // The unmeasured z13 parent can weld a row of houses to a landmark.
        // Its default 8 m extrusion would cover the model while z14 loads.
        // Keep this coarse component flat on a substantial intersection. A
        // shared edge, a few rounded vertices or a detached neighbour do not
        // suppress the rest of the block. The fine polygons remain independent.
        if (generalized && overlap >= 16 && overlap * 100L >= total) return true
        return overlap * 4 >= total * 3
    }

    fun apply(key: String, data: ByteArray, extended: Boolean = true): ByteArray {
        val mask = Mask(masks[key], if (extended) districts?.get(key) else null)
        if (mask.tour == null && mask.district == null) return data
        val tile = Proto(data)
        while (tile.more()) {
            val start = tile.pos
            when (val tag = tile.int()) {
                26 -> {
                    val layer = tile.slice()
                    val changed = buildings(layer, mask, key.startsWith("13/")) ?: continue
                    return ByteArrayOutputStream(data.size).apply {
                        write(data, 0, start)
                        field(26, changed)
                        write(data, tile.pos, tile.end - tile.pos)
                    }.toByteArray()
                }
                else -> tile.skip(tag)
            }
        }
        return data
    }

    private fun buildings(layer: Proto, mask: Mask, parent: Boolean): ByteArrayOutputStream? {
        val start = layer.pos
        var name = ""
        var keys = 0
        var values = 0
        var extent = 4096
        var hidden = -1
        while (layer.more()) {
            when (val tag = layer.int()) {
                10 -> {
                    name = layer.string()
                    if (name != "building") return null
                }
                26 -> {
                    if (layer.string() == "hide_3d") hidden = keys
                    keys++
                }
                34 -> { layer.skip(tag); values++ }
                40 -> extent = layer.int()
                else -> layer.skip(tag)
            }
        }
        if (name != "building" || extent != 4096) return null
        layer.pos = start
        var copied = start
        val result = ByteArrayOutputStream()
        while (layer.more()) {
            val pos = layer.pos
            val tag = layer.int()
            if (tag != 18) {
                layer.skip(tag)
                continue
            }
            val changed = split(layer.slice(), mask, hidden, keys, values, parent) ?: continue
            result.write(layer.bytes, copied, pos - copied)
            changed.writeTo(result)
            copied = layer.pos
        }
        if (copied == start) return null
        result.write(layer.bytes, copied, layer.end - copied)
        if (hidden < 0) {
            result.write(26)
            result.write(7)
            result.write("hide_3d".toByteArray())
        }
        result.write(byteArrayOf(34, 2, 56, 1)) // One extra dictionary value, bool true.
        return result
    }

    private fun split(feature: Proto, mask: Mask, hidden: Int, keys: Int, values: Int, parent: Boolean): ByteArrayOutputStream? {
        val start = feature.pos
        var type = 0
        var tags: Proto? = null
        var geometry: Proto? = null
        while (feature.more()) {
            when (val f = feature.int()) {
                18 -> {
                    if (tags != null) return null
                    tags = feature.slice()
                    val scan = Proto(tags.bytes, tags.pos, tags.end)
                    while (scan.more()) {
                        if (scan.int() == hidden) return null
                        scan.int()
                    }
                }
                24 -> type = feature.int()
                34 -> {
                    if (geometry != null) return null
                    geometry = feature.slice()
                }
                else -> feature.skip(f)
            }
        }
        if (type != 3 || geometry == null) return null
        val shown = Geometry()
        val replaced = Geometry()
        partition(geometry, mask, shown, replaced, parent && tags?.more() != true)
        if (replaced.size() == 0) return null
        val result = ByteArrayOutputStream()
        for (part in listOf(shown, replaced)) {
            if (part.size() == 0) continue
            val body = ByteArrayOutputStream()
            feature.pos = start
            while (feature.more()) {
                val a = feature.pos
                val tag = feature.int()
                feature.skip(tag)
                if (tag != 18 && tag != 34) body.write(feature.bytes, a, feature.pos - a)
            }
            val properties = ByteArrayOutputStream()
            if (tags != null) properties.write(tags.bytes, tags.pos, tags.end - tags.pos)
            if (part === replaced) {
                properties.uint(if (hidden < 0) keys else hidden)
                properties.uint(values)
            }
            body.field(18, properties)
            body.field(34, part)
            result.field(18, body)
        }
        return result
    }

    /** Delta coding continues across ring boundaries. Rebase the first MoveTo
     * per polygon and keep all the other commands (including holes) unchanged. */
    private class Geometry : ByteArrayOutputStream() {
        var x = 0
        var y = 0
    }

    private fun partition(data: Proto, mask: Mask, visible: Geometry, hidden: Geometry, generalized: Boolean) {
        val polygon = Path().apply { fillType = Path.FillType.EVEN_ODD }
        val ring = Path()
        var x = 0
        var y = 0
        var from = 0
        var x0 = 0
        var y0 = 0
        fun emit(end: Int, lastX: Int, lastY: Int) {
            val part = if (covered(polygon, mask, generalized)) hidden else visible
            part.write(9)
            part.uint(zigzag(x0 - part.x))
            part.uint(zigzag(y0 - part.y))
            part.write(data.bytes, from, end - from)
            part.x = lastX
            part.y = lastY
        }
        while (data.more()) {
            val pos = data.pos
            val previousX = x
            val previousY = y
            require(data.int() == 9) // MoveTo(1)
            x += data.delta()
            y += data.delta()
            val firstX = x
            val firstY = y
            val afterMove = data.pos
            ring.rewind()
            ring.moveTo(x.toFloat(), y.toFloat())
            val line = data.int()
            require(line and 7 == 2 && line ushr 3 >= 2)
            var area = 0L
            repeat(line ushr 3) {
                val dx = data.delta()
                val dy = data.delta()
                area += x.toLong() * dy - y.toLong() * dx
                x += dx
                y += dy
                require(x in -32768..32767 && y in -32768..32767)
                ring.lineTo(x.toFloat(), y.toFloat())
            }
            area += x.toLong() * firstY - y.toLong() * firstX
            require(data.int() == 15) // ClosePath(1)
            ring.close()
            if (area > 0) {
                if (from != 0) emit(pos, previousX, previousY)
                x0 = firstX
                y0 = firstY
                from = afterMove
                polygon.rewind()
            }
            require(from != 0)
            polygon.addPath(ring)
        }
        if (from != 0) emit(data.pos, x, y)
    }

    private fun zigzag(n: Int) = (n shl 1) xor (n shr 31)
}

private fun ByteArrayOutputStream.uint(value: Int) {
    var n = value
    while (n and 127 != n) {
        write(128 or (n and 127))
        n = n ushr 7
    }
    write(n)
}

private fun ByteArrayOutputStream.field(tag: Int, body: ByteArrayOutputStream) {
    write(tag)
    uint(body.size())
    body.writeTo(this)
}
