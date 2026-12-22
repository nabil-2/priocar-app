package de.nabil.priocar

import android.content.res.AssetManager
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.GZIPInputStream
import kotlin.math.abs
import kotlin.math.max

/** Interleaved position, unit normal, paint and material. Local axes in metres: +Y up, -Z forward. */
internal class AvatarMesh private constructor(
    val bytes: ByteBuffer, val widthRadius: Float, val midHeight: Float, val lengthRadius: Float
) {
    companion object {
        val models = setOf("gt3rs","spider","lc70","g63","s63","bodo","rs3","rs6","rs7")
        const val STRIDE = 32

        fun load(assets: AssetManager, id: String): AvatarMesh {
            require(id in models)
            val data = GZIPInputStream(assets.open("garage/$id.pcar")).use { it.readBytes() }
            require(data.size in (3 * STRIDE)..(120000 * 3 * STRIDE) && data.size % (3 * STRIDE) == 0)
            val buffer = ByteBuffer.allocateDirect(data.size).order(ByteOrder.LITTLE_ENDIAN)
            buffer.put(data).rewind()
            var x = 0f
            var y = 0f
            var z = 0f
            for (p in data.indices step STRIDE) {
                x = max(x,abs(buffer.getFloat(p)))
                y = max(y,abs(buffer.getFloat(p+4)))
                z = max(z,abs(buffer.getFloat(p+8)))
            }
            require(x in .6f..2f && y in .8f..3f && z in 1.5f..3.5f)
            return AvatarMesh(buffer, x, y * .455f, z)
        }
    }
}
