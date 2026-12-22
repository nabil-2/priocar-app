package de.nabil.priocar

/** CAN reports switches, not angles. Interpolate each switch independently. */
internal data class DoorPose(
    val frontLeft: Float = 0f, val frontRight: Float = 0f, val rearLeft: Float = 0f,
    val rearRight: Float = 0f, val hatch: Float = 0f
) {
    companion object {
        val SHUT = DoorPose()

        fun maskFor(id: String) = when (id) {
            "golf6r" -> 19
            "gt3rs", "bodo", "spider" -> 3
            "rs3", "rs6", "rs7", "s63", "lc70", "g63" -> 31
            else -> 0
        }

        fun from(id: String, mask: Int): DoorPose {
            val bits = if (mask in 0..31) mask and maskFor(id) else 0
            fun position(bit: Int) = if (bits and bit != 0) 1f else 0f
            return if (bits == 0) SHUT else DoorPose(position(1), position(2), position(4), position(8), position(16))
        }
    }

    private fun bucket(x: Float) = when {
        x <= 0f -> 0
        x >= 1f -> 3
        x < .5f -> 1
        else -> 2
    }
    val shadowKey: Int get() = (bucket(frontLeft) shl 8) or (bucket(frontRight) shl 6) or
        (bucket(rearLeft) shl 4) or (bucket(rearRight) shl 2) or bucket(hatch)

    fun toward(target: DoorPose, elapsed: Long): DoorPose {
        fun arc(start: Float, end: Float, duration: Long): Float {
            if (start == end || elapsed >= duration) return end
            val t = elapsed.coerceAtLeast(0L).toFloat() / duration
            return start + (end - start) * t * t * (3 - 2*t)
        }
        return DoorPose(arc(frontLeft, target.frontLeft, 485), arc(frontRight, target.frontRight, 485),
            arc(rearLeft, target.rearLeft, 485), arc(rearRight, target.rearRight, 485),
            arc(hatch, target.hatch, 760))
    }
}
