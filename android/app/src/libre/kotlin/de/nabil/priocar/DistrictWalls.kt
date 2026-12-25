package de.nabil.priocar

import android.content.res.AssetManager
import android.util.Log
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

/** Ground-level survey geometry for the single FacadeGlow worker. Query
 * cells near the actual vehicle, independently of camera tilt or rotation. */
internal class DistrictWalls private constructor(private val data: ByteBuffer) {
    private val keys: IntArray

    init {
        val src = data.duplicate()
        val signature = ByteArray(8).also { src.get(it) }
        val count = src.int
        require(signature.decodeToString() == "PRIOHW01" && count in 1..65536)
        require(src.int == src.limit() && src.int == CityLandmarks.REGION_BUILDINGS)
        var offset = 20 + count * 12
        keys = IntArray(count)
        for (i in keys.indices) {
            keys[i] = src.int
            require(i == 0 || keys[i] > keys[i - 1])
            val at = src.int
            val n = src.int
            require(at == offset && n in 1..(src.limit() - at) / 10)
            offset += n * 10
        }
        require(offset == src.limit())
    }

    /** Endpoints in metres east and north, then bottom and top in metres.
     * Each wall is indexed by its midpoint, at most 50 m from either end. */
    fun visit(origin: RoadPoint, east: Double, range: Double,
              wall: (Double, Double, Double, Double, Double, Double) -> Unit) {
        val dx = (range + 51) / east
        val dy = (range + 51) / 111320
        val src = data.duplicate()
        for (i in ((origin.lon - dx) * 500).toInt()..((origin.lon + dx) * 500).toInt()) {
            val x0 = i * 20000 - origin.lon * 1e7
            for (j in ((origin.lat - dy) * 500).toInt()..((origin.lat + dy) * 500).toInt()) {
                val id = keys.binarySearch((i shl 16) or j)
                if (id < 0) continue
                val y0 = j * 20000 - origin.lat * 1e7
                val at = data.getInt(24 + id * 12)
                val count = data.getInt(28 + id * 12)
                src.position(at)
                repeat(count) {
                    val x = (x0 + src.short) * east * 1e-7
                    val y = (y0 + src.short) * .011132
                    val u = (x0 + src.short) * east * 1e-7
                    val v = (y0 + src.short) * .011132
                    val base = src.get().toInt()
                    val top = src.get().toInt()
                    if (base in 0 until top && top <= 52 &&
                        min(x, u) <= range && max(x, u) >= -range &&
                        min(y, v) <= range && max(y, v) >= -range) {
                        wall(x, y, u, v, base * .1, top * .1)
                    }
                }
            }
        }
    }

    companion object {
        private var checked = false
        private var index: DistrictWalls? = null

        @Synchronized
        fun near(p: RoadPoint, assets: AssetManager): DistrictWalls? {
            if (p.lat !in 53.37..53.81 || p.lon !in 9.59..10.41) return null
            if (!checked) {
                checked = true
                if (CityLandmarks.coverage(assets) != null) {
                    index = runCatching {
                        DistrictWalls(mapRegionAsset(assets, "fronts", 88L * 1024 * 1024))
                    }.onFailure { Log.w("PrioCity", "No survey headlight geometry", it) }.getOrNull()
                }
            }
            return index
        }
    }
}
