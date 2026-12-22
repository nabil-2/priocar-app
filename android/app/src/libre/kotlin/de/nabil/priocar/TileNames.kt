package de.nabil.priocar

import java.io.IOException
import java.text.Normalizer
import java.util.Locale
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.sinh

/** The subset of Mapbox Vector Tile v2 used for local search. No guessing
 * address numbers by nearest street or placing a result at a tile centre. */
internal object TileNames {
    const val ZOOM = 14
    private val accents = Regex("\\p{M}+")
    private val separators = Regex("[^\\p{L}\\p{N}]+")

    fun words(s: String): String {
        val plain = Normalizer.normalize(s.lowercase(Locale.ROOT), Normalizer.Form.NFD)
            .replace(accents, "").replace("ß", "ss")
            .replace("ue", "u").replace("ae", "a").replace("oe", "o")
        return plain.replace(separators, " ").trim()
    }

    internal class Proto(
        val bytes: ByteArray,
        var pos: Int = 0,
        val end: Int = bytes.size
    ) {
        fun more() = pos < end

        fun int(): Int {
            var value = 0
            // IDs and numeric attribute values may be uint64. Only fields
            // specified as uint32 are actually read by the indexer.
            for (shift in 0..63 step 7) {
                if (!more()) invalid()
                val b = bytes[pos++].toInt()
                if (shift < 32) value = value or ((b and 127) shl shift)
                if (b >= 0) return value
            }
            invalid()
        }

        fun delta(): Int {
            val value = int()
            return (value ushr 1) xor -(value and 1)
        }

        private fun advance(count: Int): Int {
            if (count < 0 || count > end - pos) invalid()
            pos += count
            return pos - count
        }

        fun slice(): Proto {
            val start = advance(int())
            return Proto(bytes, start, pos)
        }

        fun string(): String {
            val start = advance(int())
            return String(bytes, start, pos - start, Charsets.UTF_8)
        }

        fun skip(tag: Int) {
            when (tag and 7) {
                0 -> int()
                1 -> advance(8)
                2 -> advance(int())
                5 -> advance(4)
                else -> invalid()
            }
        }
    }

    private fun invalid(): Nothing = throw IOException("Ungültige Vektorkachel")

    fun read(
        bytes: ByteArray, x: Int, y: Int,
        selected: (Double, Double) -> Boolean = { _, _ -> true },
        add: (String, Double, Double, Boolean) -> Unit
    ) {
        val tile = Proto(bytes)
        val roads = hashSetOf<String>()
        val scale = (1 shl ZOOM).toDouble()
        while (tile.more()) {
            val tag = tile.int()
            if (tag != 26) {
                tile.skip(tag)
                continue
            }
            val layer = tile.slice()
            val start = layer.pos
            var name = ""
            // A protobuf writer may put the dictionaries after the features.
            while (layer.more()) {
                when (val field = layer.int()) {
                    10 -> { name = layer.string(); break }
                    else -> layer.skip(field)
                }
            }
            val street = when (name) {
                "transportation_name" -> true
                "poi", "place", "housenumber" -> false
                else -> continue
            }
            val keys = ArrayList<String>()
            val values = ArrayList<String?>()
            var extent = 4096
            layer.pos = start
            while (layer.more()) {
                when (val field = layer.int()) {
                    26 -> keys.add(layer.string())
                    34 -> {
                        val value = layer.slice()
                        values.add(if (value.more() && value.int() == 10) value.string() else null)
                    }
                    40 -> extent = layer.int()
                    else -> layer.skip(field)
                }
            }
            if (extent !in 1..1_048_576) invalid()
            layer.pos = start
            while (layer.more()) {
                val field = layer.int()
                if (field != 18) {
                    layer.skip(field)
                    continue
                }
                val feature = layer.slice()
                var local: String? = null
                var fallback: String? = null
                var address: String? = null
                var number: String? = null
                var geometry: Proto? = null
                var type = 0
                while (feature.more()) {
                    when (val f = feature.int()) {
                        18 -> {
                            val tags = feature.slice()
                            while (tags.more()) {
                                val key = keys.getOrNull(tags.int()) ?: invalid()
                                val value = values.getOrNull(tags.int()) ?: continue
                                when (key) {
                                    "name:de", "name_de" -> local = value
                                    "name", "housename" -> if (fallback == null || key == "name") fallback = value
                                    "addr:street", "street" -> address = value
                                    "addr:housenumber", "housenumber" -> number = value
                                }
                            }
                        }
                        24 -> type = feature.int()
                        34 -> geometry = feature.slice()
                        else -> feature.skip(f)
                    }
                }
                val title = local ?: fallback
                val label = when {
                    address != null && number != null -> listOfNotNull(title, "$address $number").joinToString(" · ")
                    else -> title ?: continue
                }.trim()
                if (label.length !in 1..200 || (street && label in roads)) continue
                if (type != 1 && type != 2) continue
                val point = location(geometry ?: continue, type == 1, extent) ?: continue
                val lon = (x + point.first / extent) / scale * 360 - 180
                val lat = Math.toDegrees(atan(sinh(PI * (1 - 2 * (y + point.second / extent) / scale))))
                if (!selected(lat, lon)) continue
                if (street) roads.add(label)
                add(label, lat, lon, street)
            }
        }
    }

    // Use a point on the longest segment in this tile. Ignore features in
    // the buffer that belong to an adjacent tile.
    private fun location(data: Proto, point: Boolean, extent: Int): Pair<Double, Double>? {
        var x = 0L
        var y = 0L
        var best = 0.0
        var result: Pair<Double, Double>? = null
        while (data.more()) {
            val command = data.int()
            val move = when (command and 7) {
                1 -> true
                2 -> false
                else -> invalid()
            }
            repeat(command ushr 3) {
                val dx = data.delta().toDouble()
                val dy = data.delta().toDouble()
                x += dx.toLong()
                y += dy.toLong()
                if (point && x >= 0 && x < extent && y >= 0 && y < extent) {
                    return x.toDouble() to y.toDouble()
                }
                if (!move && !point) {
                    val lengthSquared = dx * dx + dy * dy
                    val mx = x - dx * 0.5
                    val my = y - dy * 0.5
                    if (lengthSquared > best && mx >= 0 && mx < extent && my >= 0 && my < extent) {
                        result = mx to my
                        best = lengthSquared
                    }
                }
            }
        }
        return result
    }
}
