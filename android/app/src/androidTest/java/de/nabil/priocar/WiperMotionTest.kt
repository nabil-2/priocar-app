package de.nabil.priocar

import org.junit.Assert.*
import org.junit.Test

class WiperMotionTest {
    private val now = 1800000000000L
    private val rain = RoadWeather(now, 140.0, 33.0, true, RoadWeather.RAIN, 10.0,
        .9, null, null, null, now + 600000, now + 600000, 0, false, false)

    private fun WiperMotion.at(ms: Long, w: RoadWeather? = rain, utc: Long = now + ms,
                               pixels: Float = 640f, enabled: Boolean = true, fast: Boolean = true): Float {
        advance(w, utc, ms, pixels, enabled, fast)
        return phase
    }

    private fun WiperMotion.stopped() {
        assertEquals(0f, phase, 0f)
        assertNull(delayMillis)
    }

    @Test fun oneSmoothCycleDoesNotDependOnRedrawsOrFreshTimestamps() {
        val motor = WiperMotion()
        assertEquals(0f, motor.at(0), 0f)
        assertTrue(motor.at(50) < .05f)
        assertEquals(.5f, motor.at(250, rain.copy(utcMillis = now + 250)), .0001f)
        assertEquals(1f, motor.at(500), 0f)
        assertEquals(.5f, motor.at(750, utc = now - 1500), .0001f)
        assertEquals(0f, motor.at(1000), 0f)
        assertEquals(1f, motor.at(1500), 0f)
    }

    @Test fun typeAndIntensitySelectPaceOnBothDisplays() {
        fun sweeps(kind: Int, rate: Double, fast: Boolean): Int {
            val motor = WiperMotion()
            val weather = rain.copy(kind = kind, mmPerHour = rate)
            var count = 0
            var previous = 0f
            for (ms in 0L..60000L step 40L) {
                val p = motor.at(ms, weather, fast = fast)
                assertTrue(p in 0f..1f)
                if (previous < .5f && p >= .5f) count++
                previous = p
            }
            return count
        }
        for (kind in RoadWeather.RAIN..RoadWeather.HEAVY_HAIL) {
            val sparse = sweeps(kind, .1, true)
            val steady = sweeps(kind, 5.0, true)
            val storm = sweeps(kind, 50.0, true)
            assertTrue(sparse in 7..10 && steady in (sparse + 1) until storm && storm in 70..72)
            assertEquals(steady, sweeps(kind, 5.0, false))
        }
        assertTrue(sweeps(RoadWeather.SNOW, 5.0, true) < sweeps(RoadWeather.SLEET, 5.0, true))
        assertTrue(sweeps(RoadWeather.GRAUPEL, 5.0, true) < sweeps(RoadWeather.HEAVY_HAIL, 5.0, true))
    }

    @Test fun noIdleCallbacksWithoutConfirmedPrecipitation() {
        for (w in listOf(null, rain.copy(kind = RoadWeather.DRY), rain.copy(kind = RoadWeather.UNKNOWN),
            rain.copy(mmPerHour = 0.0), rain.copy(covered = true), rain.copy(kindUntil = now),
            rain.copy(utcMillis = now - 90001), rain.copy(utcMillis = now + 3001))) {
            val motor = WiperMotion()
            motor.at(0, w)
            motor.stopped()
        }
    }

    @Test fun missingRateUsesIntermittentWipingAndWaitsWithoutFrames() {
        for (w in listOf(rain.copy(mmPerHour = null), rain.copy(rateUntil = now))) {
            val motor = WiperMotion()
            motor.at(0, w)
            assertEquals(1f, motor.at(720, w), 0f)
            assertEquals(0f, motor.at(1440, w), 0f)
            assertEquals(5500L, motor.delayMillis)
            assertEquals(0f, motor.at(6900, w), 0f)
            assertEquals(40L, motor.delayMillis)
            assertEquals(1f, motor.at(7660, w), .0001f)
        }
    }

    @Test fun intensityChangesLeaveTheCurrentStrokeIntactAndCanEndAWait() {
        val motor = WiperMotion()
        val spray = rain.copy(mmPerHour = .2)
        motor.at(0)
        assertEquals(.5f, motor.at(250, spray), .0001f)
        assertEquals(1f, motor.at(500, spray), 0f)
        motor.at(1000, spray)
        assertEquals(5500L, motor.delayMillis)
        assertEquals(0f, motor.at(1800), 0f)
        assertEquals(1f, motor.at(2300), 0f)
    }

    @Test fun repeatedChangesWhileParkedPreserveTheOriginalReturnTime() {
        val motor = WiperMotion()
        val spray = rain.copy(mmPerHour = .2)
        val light = rain.copy(mmPerHour = 1.0)
        motor.at(0)
        motor.at(1020, spray)
        assertEquals(5480L, motor.delayMillis)
        assertEquals(0f, motor.at(1800, light), 0f)
        assertEquals(1500L, motor.delayMillis)
        assertEquals(0f, motor.at(2000, spray), 0f)
        assertEquals(4500L, motor.delayMillis)
        assertEquals(0f, motor.at(3300, light), 0f)
        assertEquals(1f, motor.at(3980, light), 0f)
    }

    @Test fun dryTunnelAndExpiryReturnFromEitherDirectionThenSleep() {
        for (ms in listOf(250L, 750L)) {
            for (w in listOf(rain.copy(kind = RoadWeather.DRY), rain.copy(covered = true),
                rain.copy(kindUntil = now + ms), rain.copy(utcMillis = now + ms - 90001))) {
                val motor = WiperMotion()
                motor.at(0)
                assertEquals(.5f, motor.at(ms, w), .0001f)
                assertTrue(motor.at(ms + 120, w) in 0.1f..0.3f)
                motor.at(ms + 250, w)
                motor.stopped()
            }
        }
    }

    @Test fun withdrawalReducedMotionAndSmallMarkersCancelPendingWork() {
        for (reason in 0..3) {
            val motor = WiperMotion()
            motor.at(0)
            assertEquals(1f, motor.at(500), 0f)
            when (reason) {
                0 -> motor.at(550, null)
                1 -> motor.at(550, rain.copy(reducedMotion = true))
                2 -> motor.at(550, pixels = 100f)
                3 -> motor.at(550, enabled = false)
            }
            motor.stopped()
            assertEquals(0f, motor.at(800), 0f)
            val delay = checkNotNull(motor.delayMillis)
            assertEquals(1f, motor.at(1300, fast = false), 0f)
            assertTrue(checkNotNull(motor.delayMillis) > delay)
        }
    }
}
