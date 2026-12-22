package de.nabil.priocar

import android.content.res.AssetManager
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.GZIPInputStream
import kotlin.math.abs
import kotlin.math.max

/** Interleaved position, unit normal, paint and material. Local axes in metres: +Y up, -Z forward. */
internal class AvatarMesh private constructor(
    val bytes: ByteBuffer, val widthRadius: Float, val midHeight: Float, val lengthRadius: Float,
    val front: Axle, val rear: Axle, val opaqueVertices: Int,
    val sideHinges: FloatArray, val tailHinge: FloatArray
) {
    // At ground level y = 0, the axis height is the tire's rolling radius.
    data class Axle(val radius: Float, val z: Float) {
        init {
            require(radius in 0.2f..0.6f && abs(z) in 0.6f..2.6f)
        }

        fun angle(distance: Float) = distance.toDouble() / radius
    }

    companion object {
        val models = setOf("gt3rs","spider","lc70","g63","s63","bodo","rs3","rs6","rs7","golf6r")
        const val STRIDE = 32
        // finish.w is a categorical tag. Painted bodywork stays fixed.
        const val GLASS = 16
        const val PAINT = 32
        const val HUB = 128
        const val WHEEL = 255

        fun load(assets: AssetManager, id: String): AvatarMesh {
            require(id in models)
            val raw = GZIPInputStream(assets.open("garage/$id.pcar")).use { it.readBytes() }
            require(raw.size in (6 * STRIDE)..(120000 * 3 * STRIDE) && raw.size % (3 * STRIDE) == 0)
            val mount = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
            require((0..2).all { raw[it * STRIDE + 31].toInt() == 64 })
            val side = floatArrayOf(mount.getFloat(0), mount.getFloat(8), mount.getFloat(STRIDE+8))
            val tail = FloatArray(3) { mount.getFloat(2*STRIDE + 4*it) }
            require((side + tail).all { it.isFinite() && abs(it) < 3f })
            val data = raw.copyOfRange(3*STRIDE, raw.size)
            val buffer = ByteBuffer.allocateDirect(data.size).order(ByteOrder.LITTLE_ENDIAN)
            buffer.put(data).rewind()
            var x = 0f
            var y = 0f
            var z = 0f
            var opaque = data.size / STRIDE
            var front: Axle? = null
            var rear: Axle? = null
            for (p in data.indices step STRIDE) {
                x = max(x,abs(buffer.getFloat(p)))
                val height = buffer.getFloat(p+4)
                val depth = buffer.getFloat(p+8)
                y = max(y,abs(height))
                z = max(z,abs(depth))
                // finish.w labels the exact hub centres, so unequal tire sizes
                // and asymmetric overhangs require no model lookup table.
                val tag = data[p+31].toInt() and 255
                if ((tag and 0xf0) == GLASS && opaque == data.size / STRIDE) {
                    require(p % (STRIDE * 3) == 0)
                    opaque = p / STRIDE
                }
                if (tag == HUB) {
                    if (depth < 0f) {
                        if (front == null) front = Axle(height, depth)
                    } else if (rear == null) {
                        rear = Axle(height, depth)
                    }
                }
            }
            require(x in .6f..2f && y in .8f..3f && z in 1.5f..3.5f)
            return AvatarMesh(buffer, x, y * .455f, z, requireNotNull(front), requireNotNull(rear), opaque, side, tail)
        }
    }
}
