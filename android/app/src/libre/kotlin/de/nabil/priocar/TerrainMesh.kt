package de.nabil.priocar

import android.graphics.PointF
import androidx.annotation.Keep
import kotlin.math.*

/** A screen mesh draped over sampled ground. One texture carries the
 * entire cartography, including the route, so the two cannot slide apart.
 * Displace relative to the camera target, never relative to sea level. */
@Keep
internal class TerrainMesh(val pose: Pose, val width: Int, val height: Int,
                           elevation: (Double, Double) -> Double? = TerrainGrid.sampler()) {
    data class Pose(val lat: Double, val lon: Double, val cx: Double, val cy: Double,
                    val metresPerPixel: Double, val tilt: Double, val bearing: Double,
                    val precise: Boolean, val revision: Long)

    /** Include the exact follow target as a vertex even when Android Auto
     * has moved it off-centre to make room for a navigation panel. */
    private class Axis(val length: Int, val cells: Int, target: Double) {
        private val split = target.takeIf { it in 1.0..(length - 1.0) } ?: (length * .5)
        val middle = (split * cells / length).roundToInt().coerceIn(1, cells - 1)
        private val left = split / middle
        private val right = (length - split) / (cells - middle)
        val pixels = DoubleArray(cells + 1) { i ->
            if (i <= middle) i * left else split + (i - middle) * right
        }
        fun cell(pixel: Float): Float = (if (pixel <= split) pixel / left
            else middle + (pixel - split) / right).toFloat().coerceIn(0f, cells.toFloat())
    }

    private val cols = if (pose.precise) (width / 20).coerceIn(48, 80) else 28
    private val rows = if (pose.precise) (height / 14).coerceIn(58, 96) else 40
    private val across = Axis(width, cols, pose.cx)
    private val down = Axis(height, rows, pose.cy)
    private val stride = cols + 1
    private val dx = FloatArray(stride * (rows + 1))
    private val dy = FloatArray(dx.size)
    val triangles = ShortArray(cols * rows * 6)
    val vertices = FloatArray(dx.size * 4)

    init {
        val scale = pose.metresPerPixel
        val pitch = Math.toRadians(pose.tilt)
        val heading = Math.toRadians(pose.bearing)
        val east = sin(heading)
        val north = cos(heading)
        val metresDegree = 111319.49079
        val metresLongitude = metresDegree * cos(Math.toRadians(pose.lat))
        val anchor = if (pitch > 0 && scale > 0 && scale.isFinite())
            elevation(pose.lat, pose.lon)?.takeIf { it.isFinite() } else null
        // MapLibre's vertical field of view is 2 atan(1/3).
        val focal = 1.5 * height
        val horizon = cos(pitch)
        val up = sin(pitch)
        if (anchor != null) {
            // At street scale a DEM pixel covers several metres. Avoid
            // stretching a whole facade across a single ground sample.
            // Use ground coverage so the result is independent of density.
            fun smooth(t: Double): Double {
                val x = t.coerceIn(0.0, 1.0)
                return x * x * (3 - 2 * x)
            }
            val relief = smooth((scale * height - 160) / 1400)
            val exaggeration = .36 + 1.39 * relief
            val sides = DoubleArray(cols + 1) { col ->
                val gap = min(across.pixels[col], width - across.pixels[col])
                gap * (.17 + .55 * smooth(gap / (.24 * width)))
            }
            for (row in 1 until rows) {
                val screenY = down.pixels[row]
                val y = pose.cy - screenY
                val factor = horizon - y * up / focal
                if (factor <= .01) continue
                val forward = y * scale / factor
                for (col in 1 until cols) {
                    val x = across.pixels[col] - pose.cx
                    val right = x * scale * horizon / factor
                    val lat = pose.lat + (north * forward - east * right) / metresDegree
                    val lon = pose.lon + (east * forward + north * right) / metresLongitude
                    val z = elevation(lat, if (abs(lon) <= 180) lon else (lon + 540) % 360 - 180)
                    if (z == null || !z.isFinite()) continue
                    // Exaggerate relative height before the perspective divide.
                    // Give each peak all the headroom available to that row.
                    // A fixed screen-wide ceiling flattens distant ridgelines.
                    val delta = exaggeration * (z - anchor) * factor / (scale * horizon)
                    val lift = delta * up * (1 + y * horizon / focal) /
                        max(.45, 1 - delta * horizon / focal)
                    // Bound both sides of the lift. A peak rising near the
                    // bottom must not stretch the last texture row across
                    // the foreground. Blend the limits at the four corners.
                    val top = screenY * (if (lift > 0) .64 else .95)
                    val bottom = (height - screenY) * (if (lift > 0) .95 else .64)
                    val side = sides[col]
                    val room = 1 / sqrt(1 / (top * top) + 1 / (bottom * bottom) + 1 / (side * side))
                    dy[row * stride + col] = (-room * tanh(lift / room)).toFloat()
                }
            }
            fitSlopes(relief)
            widen(focal, horizon)
        }
        var vi = 0
        var ii = 0
        for (row in 0..rows) for (col in 0..cols) {
            val i = row * stride + col
            val u = (across.pixels[col] / width).toFloat()
            val v = (down.pixels[row] / height).toFloat()
            vertices[vi++] = 2 * (u + dx[i]/width) - 1
            vertices[vi++] = 1 - 2 * (v + dy[i]/height)
            vertices[vi++] = u
            vertices[vi++] = 1 - v
            if (row > 0 && col > 0) {
                triangles[ii++] = (i-stride-1).toShort()
                triangles[ii++] = (i-1).toShort()
                triangles[ii++] = (i-stride).toShort()
                triangles[ii++] = (i-stride).toShort()
                triangles[ii++] = (i-1).toShort()
                triangles[ii++] = i.toShort()
            }
        }
    }

    /** A cliff can project its crest over the road on the far side. Fit the
     * nearest monotone profile on each side of the camera row, preserving a
     * minimum of 35% of each triangle's height for taps and road markings.
     * Pooling adjacent inverted spans keeps a single peak or missing sample
     * from pushing an entire valley out of view. */
    private fun fitSlopes(relief: Double) {
        val gradient = (.19 + .63 * relief).toFloat()
        val means = DoubleArray(rows)
        val counts = IntArray(rows)
        val floor = DoubleArray(rows + 1) { down.pixels[it] * (.21 + .44 * relief) }
        val stretch = FloatArray(rows) { row ->
            val step = down.pixels[row + 1] - down.pixels[row]
            val distance = (down.pixels[row] - pose.cy) / (.21 * height)
            (step * (.26 + relief * (.84 + 1.3 / (1 + distance * distance)))).toFloat()
        }
        fun fit(col: Int, from: Int, to: Int) {
            var groups = 0
            for (row in from + 1 until to) {
                means[groups] = floor[row] + dy[row * stride + col]
                counts[groups++] = 1
                while (groups > 1 && means[groups-2] > means[groups-1]) {
                    val last = --groups
                    val count = counts[last - 1] + counts[last]
                    means[last - 1] += (means[last] - means[last - 1]) * counts[last] / count
                    counts[last - 1] = count
                }
            }
            val minY = floor[from] + dy[from * stride + col]
            val maxY = floor[to] + dy[to * stride + col]
            var row = from + 1
            for (group in 0 until groups) {
                val level = means[group].coerceIn(minY, maxY)
                repeat(counts[group]) {
                    dy[row * stride + col] = (level - floor[row]).toFloat()
                    row++
                }
            }
        }
        for (col in 1 until cols) {
            fit(col, 0, down.middle)
            fit(col, down.middle, rows)
            // Limit magnification across sharp elevation steps, working
            // away from the target so it never drifts during a tilt.
            for (row in down.middle - 1 downTo 1) {
                val i = row * stride + col
                dy[i] = max(dy[i], dy[i + stride] - stretch[row])
            }
            for (row in down.middle + 1 until rows) {
                val i = row * stride + col
                dy[i] = min(dy[i], dy[i - stride] + stretch[row - 1])
            }
        }
        // A sweep from the driver can carry a steep displacement into
        // the outermost cell. Bound each column by its distance to both
        // fixed sides first. This envelope changes by at most one gradient
        // step per cell, so both following sweeps preserve it. Using a
        // constant cap per column preserves the fitted vertical slopes.
        for (col in 1 until cols) {
            val x = across.pixels[col]
            val bound = gradient * min(x, width - x).toFloat()
            for (row in 1 until rows) {
                val i = row * stride + col
                dy[i] = dy[i].coerceIn(-bound, bound)
            }
        }
        // Keep adjacent columns close enough for a road across the
        // hillside to remain readable, including at a missing DEM seam.
        for (row in 1 until rows) {
            for (col in across.middle - 1 downTo 1) {
                val i = row * stride + col
                val step = gradient * (across.pixels[col + 1] - across.pixels[col]).toFloat()
                dy[i] = dy[i].coerceIn(dy[i + 1] - step, dy[i + 1] + step)
            }
            for (col in across.middle + 1 until cols) {
                val i = row * stride + col
                val step = gradient * (across.pixels[col] - across.pixels[col - 1]).toFloat()
                dy[i] = dy[i].coerceIn(dy[i - 1] - step, dy[i - 1] + step)
            }
        }
    }

    /** Lift above the anchor also brings the ground closer to the lens.
     * Apply that horizontal perspective while keeping all six incident
     * triangles facing forward. The signed area is linear in this vertex's x. */
    private fun widen(focal: Double, horizon: Double) {
        val around = intArrayOf(-1, -stride, 1-stride, 1, stride, stride-1, -1)
        for (row in 1 until rows) {
            val ratio = .24 * horizon / (focal + (pose.cy - down.pixels[row]) * horizon)
            for (col in 1 until cols) {
                val i = row * stride + col
                val x = across.pixels[col]
                var shift = (pose.cx - x) * dy[i] * ratio
                if (abs(shift) < .001) continue
                val y = down.pixels[row] + dy[i]
                for (edge in 0..5) {
                    val a = i + around[edge]
                    val b = i + around[edge + 1]
                    val ay = down.pixels[a / stride] + dy[a] - y
                    val by = down.pixels[b / stride] + dy[b] - y
                    val change = shift * (ay - by)
                    if (change >= 0) continue
                    val ax = across.pixels[a % stride] + dx[a] - x
                    val bx = across.pixels[b % stride] + dx[b] - x
                    val area = ax * by - bx * ay
                    if (-change > .6 * area) shift *= .6 * area / -change
                }
                dx[i] = shift.toFloat()
            }
        }
    }

    private fun inside(p: PointF) = p.x in 0f..width.toFloat() && p.y in 0f..height.toFloat()

    fun project(p: PointF): PointF {
        if (!inside(p)) return p
        val fx = across.cell(p.x)
        val fy = down.cell(p.y)
        val c = min(fx.toInt(), cols - 1)
        val r = min(fy.toInt(), rows - 1)
        val i = r * stride + c
        val a = fx - c
        val b = fy - r
        fun sample(d: FloatArray) = if (a + b <= 1)
            d[i] * (1-a-b) + d[i+1]*a + d[i+stride]*b
        else d[i+stride+1]*(a+b-1) + d[i+1]*(1-b) + d[i+stride]*(1-a)
        return PointF(p.x + sample(dx), p.y + sample(dy))
    }

    // Android Auto reports the drag in display pixels. Use the same mesh
    // for both operations, including when a new height tile arrives mid-drag.
    fun panTarget(focus: PointF, dx: Float, dy: Float): PointF {
        val origin = project(focus)
        return original(PointF(origin.x + dx, origin.y + dy))
    }

    /** Invert the rendered triangles directly. Near steep slopes the displacement
     * need not be a contraction, so iteratively subtracting it can miss the tap.
     * The last triangle drawn owns a pixel where foreshortened faces overlap. */
    fun original(p: PointF): PointF {
        if (!inside(p)) return p
        val x = 2.0 * p.x / width - 1
        val y = 1 - 2.0 * p.y / height
        for (i in triangles.size - 3 downTo 0 step 3) {
            val a = 4 * triangles[i]
            val b = 4 * triangles[i+1]
            val c = 4 * triangles[i+2]
            val ay = vertices[a+1].toDouble()
            val by = vertices[b+1].toDouble()
            val cy = vertices[c+1].toDouble()
            if (y < minOf(ay, by, cy) || y > maxOf(ay, by, cy)) continue
            val ax = vertices[a].toDouble()
            val bx = vertices[b].toDouble()
            val cx = vertices[c].toDouble()
            if (x < minOf(ax, bx, cx) || x > maxOf(ax, bx, cx)) continue
            val det = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
            if (abs(det) < 1e-12) continue
            val s = ((x - ax) * (cy - ay) - (y - ay) * (cx - ax)) / det
            val t = ((y - ay) * (bx - ax) - (x - ax) * (by - ay)) / det
            if (s < -1e-6 || t < -1e-6 || s + t > 1.000001) continue
            fun uv(k: Int) = vertices[a+k] * (1-s-t) + vertices[b+k] * s + vertices[c+k] * t
            return PointF((uv(2) * width).toFloat().coerceIn(0f, width.toFloat()),
                ((1 - uv(3)) * height).toFloat().coerceIn(0f, height.toFloat()))
        }
        return p
    }
}
