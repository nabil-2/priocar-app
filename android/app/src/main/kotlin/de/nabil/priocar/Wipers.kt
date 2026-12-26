package de.nabil.priocar

import android.content.res.AssetManager
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.GZIPInputStream
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * One GL-thread instance per loaded model. [pose] returns borrowed opaque
 * GL_TRIANGLES in exactly the car's local coordinates and 32-byte layout.
 * No .pcar hinge header. Upload before drawing the panes, with depth enabled.
 */
internal class Wipers private constructor(
    private val keys: FloatArray,
    private val stride: Int,
    private val frame: IntArray,
    private val local: FloatArray,
    private val corners: IntArray,
    private val stream: FloatArray,
) {
    private val transforms = FloatArray(stride)
    private val posed = FloatArray(local.size)
    private val bytes = ByteBuffer.allocateDirect(stream.size * 4).order(ByteOrder.LITTLE_ENDIAN)
    private val floats = bytes.asFloatBuffer()
    private val steps = keys.size / stride - 1
    private var previous = -1f

    /** Zero rests at the cowl, one is the far reversal. The caller owns timing. */
    fun pose(phase: Float): ByteBuffer {
        val p = if (phase.isFinite()) phase.coerceIn(0f, 1f) else 0f
        bytes.clear()
        if (p == previous) return bytes

        val at = p * steps
        val k = at.toInt().coerceAtMost(steps - 1)
        val fraction = at - k
        val base = k * stride
        val m = transforms
        for (i in m.indices) {
            val a = keys[base + i]
            m[i] = a + (keys[base + stride + i] - a) * fraction
        }

        // Transform each unique corner once, then expand the shared triangle
        // indices. Materials are invariant. One contiguous native write.
        val points = posed
        for (i in frame.indices) {
            val f = frame[i]
            val j = i * 6
            val x = local[j]
            val y = local[j + 1]
            val z = local[j + 2]
            val a = local[j + 3]
            val b = local[j + 4]
            val c = local[j + 5]
            for (d in 0..2) {
                val u = m[f + 3 + d]
                val v = m[f + 6 + d]
                val w = m[f + 9 + d]
                points[j + d] = m[f + d] + x * u + y * v + z * w
                points[j + d + 3] = a * u + b * v + c * w
            }
        }
        for (i in corners.indices) {
            val j = corners[i]
            val dst = i * 8
            for (d in 0..5) stream[dst + d] = points[j + d]
        }
        floats.rewind()
        floats.put(stream)
        previous = p
        return bytes
    }

    companion object {
        private val name = Regex("[a-z0-9]{2,16}")

        fun load(assets: AssetManager, model: String): Wipers? {
            if (!name.matches(model)) return null
            return try {
                assets.open("garage/wipers.wit").use { topology ->
                    assets.open("garage/$model.wip").use { motion -> decode(topology, motion) }
                }
            } catch (_: Exception) {
                null
            }
        }

        private fun unpack(source: InputStream, tag: String): ByteBuffer {
            val bytes = ByteArray(65536)
            var length = 0
            GZIPInputStream(source).use { input ->
                while (true) {
                    require(length < bytes.size)
                    val n = input.read(bytes, length, bytes.size - length)
                    if (n < 0) break
                    length += n
                }
            }
            val data = ByteBuffer.wrap(bytes, 0, length).order(ByteOrder.LITTLE_ENDIAN)
            for (ch in tag) require(data.get().toInt() == ch.code)
            return data
        }

        private fun ByteBuffer.u8() = get().toInt() and 255
        private fun ByteBuffer.u16() = short.toInt() and 65535

        internal fun decode(topology: InputStream, motion: InputStream): Wipers {
            val shape = unpack(topology, "WIT1")
            val frames = shape.u8()
            val paints = shape.u8()
            val count = shape.u16()
            val size = shape.u16()
            require(frames in 1..96 && paints in 1..32 && count in 1..4096)
            require(size in 3..12000 && size % 3 == 0)
            require(shape.remaining() == paints * 8 + count * 11 + size * 2)
            val palette = FloatArray(paints * 2) {
                val bits = shape.int
                if (it % 2 == 1) require(bits ushr 24 == 0)
                Float.fromBits(bits)
            }
            val frame = IntArray(count)
            val local = FloatArray(count * 6)
            val colors = IntArray(count)
            for (i in 0 until count) {
                frame[i] = shape.u8().also { require(it < frames) } * 12
                val j = 6 * i
                for (d in 0..2) {
                    val mm = shape.short.toInt()
                    require(abs(mm) <= 6000)
                    local[j + d] = mm * .00001f
                }
                val a = shape.get().toInt()
                val b = shape.get().toInt()
                val c = shape.get().toInt()
                val length = sqrt((a * a + b * b + c * c).toFloat())
                require(length in 125f..129f)
                local[j + 3] = a / length
                local[j + 4] = b / length
                local[j + 5] = c / length
                colors[i] = shape.u8().also { require(it < paints) } * 2
            }
            val stream = FloatArray(size * 8)
            val corners = IntArray(size) { i ->
                val v = shape.u16()
                require(v < count)
                stream[i * 8 + 6] = palette[colors[v]]
                stream[i * 8 + 7] = palette[colors[v] + 1]
                v * 6
            }

            val motionData = unpack(motion, "WIP1")
            val samples = motionData.u8()
            require(samples in 2..40 && motionData.u8() == frames && motionData.u16() == 0)
            require(motionData.remaining() == samples * frames * 18)
            val stride = frames * 12
            val keys = FloatArray(stride * samples)
            val last = IntArray(frames * 9)
            for (k in 0 until samples) {
                for (node in 0 until frames) {
                    val dst = k * stride + node * 12
                    for (d in 0..8) {
                        val index = node * 9 + d
                        val value = last[index] + motionData.short.toInt()
                        require(abs(value) <= 32767)
                        last[index] = value
                        if (d < 3) keys[dst + d] = value * .0001f
                        else keys[dst + if (d < 6) d else d + 3] = value / 32767f
                    }
                    var t2 = 0f
                    var n2 = 0f
                    var dot = 0f
                    for (d in 0..2) {
                        val a = (d + 1) % 3
                        val b = (d + 2) % 3
                        // Lateral axis = normal x tangent.
                        keys[dst + 6 + d] = keys[dst + 9 + a] * keys[dst + 3 + b] -
                            keys[dst + 9 + b] * keys[dst + 3 + a]
                        val t = keys[dst + 3 + d]
                        val n = keys[dst + 9 + d]
                        t2 += t * t
                        n2 += n * n
                        dot += t * n
                    }
                    require(abs(1 - t2) < .001f && abs(1 - n2) < .001f && abs(dot) < .001f)
                }
            }
            return Wipers(keys, stride, frame, local, corners, stream)
        }
    }
}
