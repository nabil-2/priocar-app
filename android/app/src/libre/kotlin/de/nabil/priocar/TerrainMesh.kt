package de.nabil.priocar

import android.graphics.PointF
import androidx.annotation.Keep
import kotlin.math.*

/** A regular screen mesh draped over sampled ground. One texture carries the
 * entire cartography, including the route, so the two cannot slide apart.
 * Displace relative to the camera target, never relative to sea level. */
@Keep
internal class TerrainMesh(val pose: Pose, val width: Int, val height: Int,
                           elevation: (Double, Double) -> Double? = TerrainGrid::elevation) {
    data class Pose(val lat: Double, val lon: Double, val cx: Double, val cy: Double,
                    val metresPerPixel: Double, val tilt: Double, val bearing: Double,
                    val precise: Boolean, val revision: Long)

    private val cols = if (pose.precise) 40 else 25
    private val rows = if (pose.precise) 54 else 32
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
        val travel = height * .21
        var vi = 0
        var ii = 0
        for (row in 0..rows) for (col in 0..cols) {
            val i = row * stride + col
            val u = col.toDouble() / cols
            val v = row.toDouble() / rows
            val x = u * width - pose.cx
            val y = pose.cy - v * height
            val factor = horizon - y * up / focal
            if (anchor != null && factor > .01 && col in 1 until cols && row in 1 until rows) {
                val forward = y * scale / factor
                val right = x * scale * horizon / factor
                val lat = pose.lat + (north * forward - east * right) / metresDegree
                val lon = pose.lon + (east * forward + north * right) / metresLongitude
                val z = elevation(lat, if (abs(lon) <= 180) lon else (lon + 540) % 360 - 180)
                if (z != null && z.isFinite()) {
                    // Perspective shortens the rays toward distant mountains.
                    // Taper into the viewport border, for which there are no
                    // off-screen pixels to fill the reverse slope.
                    val delta = (z - anchor) / scale * factor / horizon
                    val lift = travel * tanh(delta / travel)
                    val edge = min(1.0, min(min(u, 1-u), min(v, 1-v)) * 6)
                    val fade = edge * edge * (3 - 2 * edge)
                    val heightPx = lift * fade / (1 - lift * horizon / focal)
                    dx[i] = (x * heightPx * horizon * up / focal).toFloat()
                    dy[i] = (-heightPx * (up + y * horizon * up / focal)).toFloat()
                }
            }
            if (row > 0 && col > 0) {
                triangles[ii++] = (i-stride-1).toShort()
                triangles[ii++] = (i-1).toShort()
                triangles[ii++] = (i-stride).toShort()
                triangles[ii++] = (i-stride).toShort()
                triangles[ii++] = (i-1).toShort()
                triangles[ii++] = i.toShort()
            }
        }
        // Limit folds over cliffs and incomplete tile seams. Render in row order
        // so near slopes cover far ones. Maintain a usable touch surface.
        for (row in 1 until rows) for (col in 1 until cols) {
            val i = row * stride + col
            dy[i] = max(dy[i], dy[i-stride] - .70f * height/rows)
        }
        for (row in rows-1 downTo 1) for (col in 1 until cols) {
            val i = row * stride + col
            dy[i] = min(dy[i], dy[i+stride] + .70f * height/rows)
        }
        for (i in dx.indices) {
            val u = (i % stride).toFloat()/cols
            val v = (i / stride).toFloat()/rows
            vertices[vi++] = 2 * (u + dx[i]/width) - 1
            vertices[vi++] = 1 - 2 * (v + dy[i]/height)
            vertices[vi++] = u
            vertices[vi++] = 1 - v
        }
    }

    private fun inside(p: PointF) = p.x in 0f..width.toFloat() && p.y in 0f..height.toFloat()

    fun project(p: PointF): PointF {
        if (!inside(p)) return p
        val fx = p.x * cols / width
        val fy = p.y * rows / height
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
