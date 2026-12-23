package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class VehicleSignalsTest {
    private val decoder = PqSignals()

    // Fixed receive fixtures. 0x2328 >> 1 = 4500 hundredths of a km/h.
    private val wheels = byteArrayOf(40, 35, 40, 35, 40, 35, 40, 35)
    private fun feed(i: Int, speed: Int = 4500, clock: Long = 1000L + i * 20,
                     counter: Int = i and 15, stationary: Boolean = false) {
        decoder.accept(0x4a0, if (stationary) ByteArray(8) else wheels, clock)
        val raw = speed shl 1
        decoder.accept(0x1a0, byteArrayOf(0, 0, raw.toByte(), (raw shr 8).toByte(),
            0, 0, 0, counter.toByte()), clock)
    }

    @Test fun rollingCounterWrapAndWheelAgreementAreRequired() {
        for (i in 0..5) feed(i)
        assertNull(decoder.sample(1100))
        for (i in 6..25) feed(i)
        assertEquals(12.5, decoder.sample(1500)!!.mps, 0.0001)
        assertNull(decoder.sample(1800))
        feed(26, speed = 0)
        assertNull(decoder.sample(1520))
    }

    @Test fun duplicatesAndBatchedFramesDoNotProveMotion() {
        for (i in 0..60) feed(i, counter = 2)
        assertNull(decoder.sample(2200))
        for (i in 0..30) feed(i, clock = 2250)
        assertNull(decoder.sample(2250))
        for (i in 0..25) decoder.accept(0x1a0, ByteArray(7), 2280L + i * 10)
        assertNull(decoder.sample(2550))
    }

    @Test fun substituteAndFaultValuesFallBackImmediately() {
        for (flag in listOf(64, 128)) {
            for (i in 0..24) feed(i, clock = 3000L + i * 20 + flag * 1000)
            val at = 3500L + flag * 1000
            assertNotNull(decoder.sample(at))
            feed(25, counter = flag or 9, clock = at)
            assertNull(decoder.sample(at))
        }
    }

    @Test fun wheelsAloneAndPersistentDisagreementCannotActivate() {
        for (i in 0..30) feed(i, speed = 9000)
        assertNull(decoder.sample(1600))
        for (i in 31..52) feed(i, speed = 0, stationary = true)
        val stopped = decoder.sample(2040)!!
        assertEquals(0.0, stopped.mps, 0.0)
        assertNull(stopped.reverse)
        assertNull(stopped.lamps)
        decoder.accept(0x4a0, ByteArray(8) { -1 }, 2050)
        assertNull(decoder.sample(2050))
    }

    @Test fun lampsAndReverseRequireGatewayFramesAndExpireSeparately() {
        for (i in 0..20) feed(i)
        val light = byteArrayOf(0, 0, 0, 16, 4, 0, 1, 8)
        decoder.accept(0x390, light, 1400)
        assertNull(decoder.sample(1400)!!.reverse)
        decoder.accept(0x390, light, 1450)
        decoder.accept(0x390, light, 1500)
        assertEquals(13, decoder.sample(1500)!!.lamps)
        assertEquals(true, decoder.sample(1500)!!.reverse)
        decoder.accept(0x390, byteArrayOf(0,0,0,0,8,0,0,0), 1510)
        assertEquals(2, decoder.sample(1510)!!.lamps)
        assertEquals(false, decoder.sample(1510)!!.reverse)
        for (i in 21..53) feed(i)
        assertNull(decoder.sample(2060)!!.lamps)
        assertNull(decoder.sample(2060)!!.reverse)
    }

    @Test fun independentSourcesExpireAndSwitchWithoutMistakingMissingForZero() {
        val state = VehicleReadings()
        val pq = PqSignals.Sample(3.0, 3100, true, 9, 3010)
        fun read(t: Long) = state.snapshot(t, "Android Auto", "USB", pq)
        assertTrue(state.put(0.0, 1000, 1030))
        assertFalse(state.put(5.0, 950, 1040))
        assertFalse(state.put(5.0, 1070, 1040))
        assertEquals("Android Auto", read(3199).source)
        assertEquals(0.0, read(3199).mps!!, 0.0)
        assertEquals("USB", read(3200).source)
        assertEquals(true, read(3200).reverse)
        assertEquals(true, read(3200).night)
        state.night = false
        state.reverse = false
        assertEquals(false, read(3200).reverse)
        assertEquals(false, read(3200).night)
        assertNull(read(3520).lights)
        assertNull(read(3600).mps)
        assertNull(read(3600).source)
        state.clear()
        assertNull(read(3600).reverse)
        for (bad in listOf(-1.0, Double.NaN, Double.POSITIVE_INFINITY, 111.0)) {
            state.put(bad, 4000, 4000)
            assertNull(read(4000).mps)
        }
    }

    @Test fun speedFaultsRespectMeasurementOrderAndCannotBeReplayed() {
        val state = VehicleReadings()
        assertTrue(state.put(12.5, 4000, 4100))
        assertFalse(state.put(null, 3950, 4120))
        assertFalse(state.put(0.0, 4000, 4130))
        assertEquals(12.5, state.speed(4140)!!, 0.0)
        assertTrue(state.put(null, 4200, 4300))
        assertFalse(state.put(8.0, 4150, 4310))
        assertFalse(state.put(8.0, 4200, 4320))
        assertNull(state.speed(4320))
        assertTrue(state.put(5.0, 4250, 4330))
        assertFalse(state.put(null, 5000, 4340))
        assertEquals(5.0, state.speed(4340)!!, 0.0)
        assertTrue(state.put(null, 0, 4350))
        assertFalse(state.put(5.0, 4250, 4360))
        assertNull(state.speed(4360))
    }

    @Test fun signedYawNeedsGoodCounterStatusAndChecksum() {
        for (i in 0..20) feed(i)
        fun rotation(i: Int, high: Int, bad: Boolean = false) {
            val data = byteArrayOf(123, high.toByte(), 0, 0, 0, 0, (i shl 4).toByte(), 0)
            for (p in 0..6) data[7] = (data[7].toInt() xor data[p].toInt()).toByte()
            if (bad) data[7] = (data[7].toInt() xor 1).toByte()
            decoder.accept(0x4a8, data, 1400L + i * 20)
        }
        rotation(0, 0)
        rotation(1, 0)
        assertNull(decoder.sample(1420)!!.yaw)
        rotation(2, 0)
        assertEquals(-1.23, decoder.sample(1440)!!.yaw!!, 1e-6)
        rotation(3, 128)
        assertEquals(1.23, decoder.sample(1460)!!.yaw!!, 1e-6)
        rotation(4, 64)
        assertNull(decoder.sample(1480)!!.yaw)
        for (i in 5..7) rotation(i, 0)
        rotation(8, 0, true)
        assertNull(decoder.sample(1560)!!.yaw)
    }

    @Test fun doorsAndHazardsAreIndependentOfTheFlashingLampState() {
        for (i in 0..20) feed(i)
        val data = byteArrayOf(0, 0, 1, 12, 12, 10, 0, 0)
        for (i in 0..2) decoder.accept(0x390, data, 1400L + i * 20)
        assertEquals(31, decoder.sample(1440)!!.doors)
        assertEquals(3, decoder.sample(1440)!!.indicators)
        decoder.accept(0x390, ByteArray(8), 1480)
        assertEquals(3, decoder.sample(1480)!!.indicators)
        assertEquals(0, decoder.sample(1480)!!.lamps)
        assertEquals(0, decoder.sample(1480)!!.doors)
        for (i in 25..49) feed(i)
        assertNull(decoder.sample(1980)!!.indicators)
        assertNull(decoder.sample(1980)!!.doors)
    }

    @Test fun rangeExpiresAtMeasurementDeadlineEvenOnAConnectedPort() {
        val state = VehicleReadings()
        fun read(t: Long) = state.snapshot(t, "Android Auto", null, null, true)
        assertTrue(state.putRange(0.0, 5000, 5001))
        assertEquals(0.0, read(5001).range!!, 0.0)
        assertTrue(state.putRange(120000.0, 6000, 6002))
        assertFalse(state.putRange(10000.0, 5999, 6005))
        assertFalse(state.putRange(10000.0, 7001, 7000))
        assertEquals(120000.0, read(65999).range!!, 0.0)
        assertNull(read(66000).range)
        assertEquals(true, read(66000).linked)
        state.putRange(Double.NaN, 67000, 67000)
        assertNull(read(67000).range)
        assertFalse(state.putRange(190000.0, 66000, 68000))
        assertFalse(state.putRange(190000.0, 67000, 68000))
        assertTrue(state.putRange(190000.0, 68000, 68000))
    }

    @Test fun yawAndBodyAgeIndependentlyAndLinkSuspensionIsUnknown() {
        val state = VehicleReadings()
        val pq = PqSignals.Sample(10.0, 1400, false, 1, 1200, 1, 4, -3.2, 1000)
        fun read(t: Long) = state.snapshot(t, "Android Auto", "USB", pq, true)
        assertEquals(-3.2, read(1499).yaw!!, 1e-6)
        assertNull(read(1500).yaw)
        assertEquals(4, read(1500).doors)
        assertEquals(1, read(1699).indicators)
        assertNull(read(1700).doors)
        assertEquals(10.0, read(1700).mps!!, 0.0)
        assertNull(read(1900).mps)
        assertEquals(true, read(1900).linked)
        assertNull(state.snapshot(1900, "Android Auto", null, null).linked)
        assertEquals(false, state.snapshot(1900, "Android Auto", null, null, false).linked)
    }
}
