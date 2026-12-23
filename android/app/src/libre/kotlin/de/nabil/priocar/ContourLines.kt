package de.nabil.priocar

import kotlin.math.*

/** A world-anchored, regular Web Mercator grid. One sample either side of a
 * viewport boundary belongs to the same grid on the next pan. */
internal data class ContourWindow(
    val size: Int, val left: Int, val top: Int, val right: Int, val bottom: Int,
    val interval: Int
) {
    companion object {
        private fun y(lat: Double) = .5 - asinh(tan(Math.toRadians(lat.coerceIn(-85.051128, 85.051128)))) / (2 * PI)

        fun around(zoom: Double, lat: Double, west: Double, north: Double,
                   east: Double, south: Double, precise: Boolean): ContourWindow? {
            if (zoom !in 8.0..18.0 || !lat.isFinite() || !west.isFinite() ||
                !east.isFinite() || !north.isFinite() || !south.isFinite()) return null
            val level = ceil(zoom).toInt()
            val metres = 40075016.686 * cos(Math.toRadians(lat)) / (512L shl level)
            // Keep neighbouring lines distinct as the map scale changes.
            val step = when {
                metres <= 1.9 -> 10
                metres <= 3.0 -> 20
                metres <= 9 -> 40
                metres <= 21 -> 100
                metres <= 45 -> 200
                else -> 500
            }
            // Overscan in whole blocks. Bound both the grid and the number
            // of interpolated crossings independently on large car displays.
            var size = 1 shl (level + if (precise) 6 else 5)
            val limit = if (precise) 122_880 else 55_296
            val block = 24
            while (size >= 256) {
                fun start(v: Double) = (floor(v * size / block).toInt() - 1) * block
                fun end(v: Double) = (ceil(v * size / block).toInt() + 1) * block
                val x0 = start(west / 360 + .5)
                val x1 = end((if (east < west) east + 360 else east) / 360 + .5)
                val y0 = max(0, start(y(north)))
                val y1 = min(size, end(y(south)))
                if (x1 <= x0 || y1 <= y0) return null
                if ((x1 - x0 + 1L) * (y1 - y0 + 1L) <= limit)
                    return ContourWindow(size, x0, y0, x1, y1, step)
                size /= 2
            }
            return null
        }
    }

    private fun latitude(y: Double) = Math.toDegrees(atan(sinh(PI * (1 - 2 * (top + y) / size))))
    private fun longitude(x: Double) = ((left + x) * 360 / size + 360) % 360 - 180

    fun draw(elevation: (Double, Double) -> Double?, cancelled: () -> Boolean): String? {
        val width = right - left + 1
        val height = bottom - top + 1
        val samples = DoubleArray(width * height)
        val lon = DoubleArray(width) { longitude(it.toDouble()) }
        for (row in 0 until height) {
            if (cancelled()) return null
            val lat = latitude(row.toDouble())
            for (col in lon.indices)
                samples[row * width + col] = elevation(lat, lon[col]) ?: Double.NaN
        }
        val index = if (interval == 40 || interval == 20) 200 else interval * 5
        val result = StringBuilder("""{"type":"FeatureCollection","features":[""")
        var count = 0
        ContourLines.trace(width, samples, interval) { metres, path ->
            // Don't bridge the date line, missing DEM cells or the sea.
            if (metres <= 0 || path.size < 4 || (1 until path.size).any { i ->
                    abs(longitude(path[i-1].x) - longitude(path[i].x)) > 180
                }) return@trace
            if (count++ != 0) result.append(',')
            val major = if (metres % index == 0) 1 else 0
            result.append("""{"type":"Feature","properties":{"index":""").append(major)
                .append(""","label":"""").append(metres).append(""" m"},"geometry":{"type":"LineString","coordinates":[""")
            for ((i, point) in path.withIndex()) {
                if (i > 0) result.append(',')
                result.append('[').append(longitude(point.x)).append(',').append(latitude(point.y)).append(']')
            }
            result.append("]}}")
        }
        return result.append("]}").toString()
    }
}

/** Marching squares with a shared node per edge and contour height. Long,
 * connected curves let MapLibre place the elevation along the line. */
internal object ContourLines {
    internal class Node(val x: Double, val y: Double, val metres: Int) {
        var next: Node? = null
        var previous: Node? = null
        var used = false
        fun connect(node: Node) {
            if (next == null) next = node else previous = node
            if (node.next == null) node.next = this else node.previous = this
        }
    }

    fun trace(width: Int, h: DoubleArray, interval: Int, line: (Int, List<Node>) -> Unit) {
        require(width >= 2 && h.size % width == 0 && interval > 0)
        val nodes = HashMap<Long, Node>()
        // Trace the index contours first if a very steep area would exhaust
        // the budget. This keeps complete curves instead of cutting off rows.
        var stride = interval
        while (true) {
            nodes.clear()
            cells@ for (i in 0 until h.size - width) {
                if (i % width == width - 1) continue
                val a = h[i]
                val b = h[i + 1]
                val c = h[i + width + 1]
                val d = h[i + width]
                val lo = min(min(a, b), min(c, d))
                val hi = max(max(a, b), max(c, d))
                if (!lo.isFinite() || !hi.isFinite() || hi < stride) continue
                var z = max(1, floor(lo / stride).toInt() + 1) * stride
                while (z <= hi) {
                    if (nodes.size > 46000) break@cells
                    val x = (i % width).toDouble()
                    val y = (i / width).toDouble()
                    val key = (z.toLong() shl 32) + 2L * i
                    val top = if ((a < z) != (b < z)) nodes.getOrPut(key) {
                        Node(x + (z - a) / (b - a), y, z)
                    } else null
                    val right = if ((b < z) != (c < z)) nodes.getOrPut(key + 3) {
                        Node(x + 1, y + (z - b) / (c - b), z)
                    } else null
                    val bottom = if ((d < z) != (c < z)) nodes.getOrPut(key + width * 2) {
                        Node(x + (z - d) / (c - d), y + 1, z)
                    } else null
                    val left = if ((a < z) != (d < z)) nodes.getOrPut(key + 1) {
                        Node(x, y + (z - a) / (d - a), z)
                    } else null
                    when {
                        top != null && right != null && bottom != null && left != null -> {
                            // Asymptotic decider for a saddle, independent of winding.
                            if ((a-z)*(c-z) > (b-z)*(d-z)) {
                                top.connect(right)
                                bottom.connect(left)
                            } else {
                                top.connect(left)
                                right.connect(bottom)
                            }
                        }
                        top != null -> top.connect(right ?: bottom ?: checkNotNull(left))
                        right != null -> right.connect(bottom ?: checkNotNull(left))
                        else -> checkNotNull(bottom).connect(checkNotNull(left))
                    }
                    z += stride
                }
            }
            if (nodes.size <= 46000) break
            stride *= 2
        }
        fun walk(first: Node) {
            val path = ArrayList<Node>()
            var current: Node? = first
            while (current != null && !current.used) {
                current.used = true
                path.add(current)
                current = current.next?.takeUnless { it.used } ?: current.previous
            }
            if (first.previous != null) path.add(first)
            line(first.metres, path)
        }
        for (node in nodes.values) if (!node.used && node.previous == null) walk(node)
        for (node in nodes.values) if (!node.used) walk(node)
    }
}
