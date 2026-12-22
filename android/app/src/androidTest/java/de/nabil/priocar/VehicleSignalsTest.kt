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
}
