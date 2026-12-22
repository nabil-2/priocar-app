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
        const val GATEWAY = 0x390
        const val EXPIRY = 500L
        fun filters() = intArrayOf(SPEED, WHEELS, GATEWAY)
    }

    data class Sample(
        val mps: Double, val time: Long, val reverse: Boolean?,
        val lamps: Int?, val bodyTime: Long
    ) {
        fun current(now: Long) = now - time in 0 until EXPIRY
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
    private var bodyAt = -1L
    private var bodyCount = 0
    private var verifiedAt = -1L

    private fun ByteArray.u(i: Int) = this[i].toInt() and 255
    private fun ByteArray.rate(i: Int) = (u(i) or (u(i + 1) shl 8)) ushr 1

    private fun expire() {
        matches = 0
        counter = -1
        verifiedAt = -1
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
            GATEWAY -> {
                // In this message the non-multiplexed fields report the actual
                // lamp states. They do not prove an intended turn or lane.
                reverse = bytes.u(3) and 0x10 != 0
                lamps = ((bytes.u(4) ushr 2) and 3) or
                    ((bytes.u(7) and 8) ushr 1) or ((bytes.u(6) and 1) shl 3)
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
        return Sample(speed / 360.0, speedAt, reverse.takeIf { body }, lamps.takeIf { body }, bodyAt)
    }
}
