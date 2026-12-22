package de.nabil.priocar

import kotlin.math.abs
import kotlin.math.max

/** Passive VW PQ powertrain decoding. No diagnostics, no commands. Signal
 * definitions and applicability limits are documented in docs/vehicle-inputs.md.
 * A matching identifier alone is never enough to select this vehicle profile. */
internal class PqSignals {
    companion object {
        const val SPEED = 0x1a0
        const val WHEELS = 0x4a0
        const val YAW = 0x4a8
        const val GATEWAY = 0x390
        const val EXPIRY = 500L
        fun filters() = intArrayOf(SPEED, WHEELS, GATEWAY, YAW)
    }

    data class Sample(
        val mps: Double, val time: Long, val reverse: Boolean?,
        val lamps: Int?, val bodyTime: Long,
        val indicators: Int? = null, val doors: Int? = null,
        val yaw: Double? = null, val yawTime: Long = -1
    ) {
        fun current(now: Long) = now - time in 0 until EXPIRY
        fun yawCurrent(now: Long) = yaw != null && now - yawTime in 0 until EXPIRY
        fun bodyCurrent(now: Long) = lamps != null && now - bodyTime in 0 until EXPIRY
    }

    private var speed = 0
    private var speedAt = -1L
    private var counter = -1
    private var matches = 0
    private var wheelAt = -1L
    private var wheels = -1
    private var wheelCount = 0
    private var reverse = false
    private var lamps = 0
    private var leftAt = -1L
    private var rightAt = -1L
    private var doors = 0
    private var yaw = 0.0
    private var yawAt = -1L
    private var yawSequence = -1
    private var yawCount = 0
    private var bodyAt = -1L
    private var bodyCount = 0
    private var verifiedAt = -1L

    private fun ByteArray.u(i: Int) = this[i].toInt() and 255
    private fun ByteArray.rate(i: Int) = (u(i) or (u(i + 1) shl 8)) ushr 1

    private fun expire() {
        matches = 0
        counter = -1
        verifiedAt = -1
        yawCount = 0
    }

    fun accept(id: Int, bytes: ByteArray, now: Long) {
        if (now < 0 || bytes.size != 8) return
        when (id) {
            WHEELS -> {
                val rates = IntArray(4) { bytes.rate(it * 2) }
                rates.sort()
                val median = (rates[1] + rates[2]) / 2
                if (rates.last() > 32600 || rates.last() - rates.first() > max(900, median / 4)) {
                    wheelCount = 0
                    wheels = -1
                    expire()
                    return
                }
                wheelCount = if (wheelAt >= 0 && now - wheelAt in 0..180) (wheelCount + 1).coerceAtMost(4) else 1
                wheels = median
                wheelAt = now
            }
            SPEED -> {
                val current = bytes.rate(2)
                val seq = bytes.u(7) and 15
                // Reject substituted speeds, diagnostics, ESP faults and sentinels.
                if (current > 32639 || bytes.u(7) and 0xc0 != 0 || bytes.u(1) and 0x80 != 0) {
                    expire()
                    return
                }
                val dt = now - speedAt
                val advance = (seq - counter) and 15
                if (counter >= 0 && dt in 0..120 && advance == 0) return
                if (counter < 0 || dt !in 0..120 || advance !in 1..3 ||
                    abs(speed - current) > 160 + dt * 5) expire()
                counter = seq
                speed = current
                speedAt = now
                if (wheelCount < 3 || now - wheelAt !in 0..160 ||
                    abs(current - wheels) > max(350, current / 9)) {
                    matches = 0
                    verifiedAt = -1
                    return
                }
                if (matches == 0) verifiedAt = now
                matches = (matches + 1).coerceAtMost(12)
            }
            YAW -> {
                // VW PQ Bremse_5. Confirm the rolling nibble and XOR over all
                // eight bytes, including CHECKSUM. Bit 14 flags invalid yaw.
                val rate = bytes.u(0) or ((bytes.u(1) and 63) shl 8)
                val seq = bytes.u(6) ushr 4
                val delta = (seq - yawSequence) and 15
                var check = 0
                for (i in bytes.indices) check = check xor bytes.u(i)
                if (check != 0 || bytes.u(1) and 0x40 != 0 || rate > 10000) {
                    yawCount = 0
                    return
                }
                if (yawCount > 0 && delta == 0) return
                yawCount = if (yawCount > 0 && now - yawAt in 1..100 && delta in 1..3)
                    (yawCount + 1).coerceAtMost(4) else 1
                // Vehicle yaw is positive on left turns. The navigation
                // bearing increases clockwise, hence the reversed sign.
                yaw = (if (bytes.u(1) and 0x80 == 0) -rate else rate) / 100.0
                yawAt = now
                yawSequence = seq
            }
            GATEWAY -> {
                // In this message the non-multiplexed fields report the actual
                // lamp states. They do not prove an intended turn or lane.
                reverse = bytes.u(3) and 0x10 != 0
                lamps = ((bytes.u(4) ushr 2) and 3) or
                    ((bytes.u(7) and 8) ushr 1) or ((bytes.u(6) and 1) shl 3)
                // Driver, front passenger, rear left, rear right and hatch.
                doors = (bytes.u(2) and 1) or (bytes.u(5) and 2) or
                    (bytes.u(3) and 12) or ((bytes.u(5) and 8) shl 1)
                if (now - bodyAt !in 0..350) {
                    leftAt = -1L
                    rightAt = -1L
                }
                if (lamps and 1 != 0) leftAt = now
                if (lamps and 2 != 0) rightAt = now
                bodyCount = if (bodyAt >= 0 && now - bodyAt in 0..350) (bodyCount + 1).coerceAtMost(4) else 1
                bodyAt = now
            }
        }
    }

    fun sample(now: Long): Sample? {
        // Require independent rolling sequences from two messages over time.
        if (matches < 8 || verifiedAt < 0 || speedAt - verifiedAt < 160 ||
            now - speedAt !in 0 until EXPIRY || now - wheelAt !in 0..200) return null
        val body = bodyCount >= 3 && now - bodyAt in 0 until EXPIRY
        // Preserve actual lamp pulses on the mesh. Only the intent hint
        // bridges the short dark interval. Both directions suppress a hint.
        val left = leftAt >= 0 && now - leftAt in 0..750
        val right = rightAt >= 0 && now - rightAt in 0..750
        val hint = (if (left) 1 else 0) or (if (right) 2 else 0)
        return Sample(speed / 360.0, speedAt, reverse.takeIf { body }, lamps.takeIf { body }, bodyAt,
            hint.takeIf { body }, doors.takeIf { body },
            yaw.takeIf { yawCount >= 3 && now - yawAt in 0 until EXPIRY }, yawAt)
    }
}
