package de.nabil.priocar

import android.content.pm.PackageManager
import androidx.car.app.hardware.common.CarValue
import androidx.car.app.hardware.common.OnCarDataAvailableListener
import androidx.car.app.hardware.info.Speed
import androidx.car.app.hardware.info.EnergyLevel
import androidx.car.app.hardware.info.EnergyProfile
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Real AndroidX speed messages. No actual permission requests or host required. */
@RunWith(AndroidJUnit4::class)
class AndroidAutoSpeedTest {
    private class Fake : AndroidAutoSpeed.Host {
        override var supported = true
        override var located = true
        override var allowed = true
        override var energyAllowed = true
        var energy: OnCarDataAvailableListener<EnergyLevel>? = null
        override fun addEnergy(listener: OnCarDataAvailableListener<EnergyLevel>) { energy = listener }
        override fun removeEnergy(listener: OnCarDataAvailableListener<EnergyLevel>) {
            assertSame(energy, listener)
            energy = null
        }
        var requests = 0
        var adds = 0
        var removes = 0
        var fail = false
        var result: (() -> Unit)? = null
        var callback: OnCarDataAvailableListener<Speed>? = null
        var now = 10000L
        val samples = mutableListOf<Pair<Double?, Long>>()
        val ranges = mutableListOf<Pair<Double?, Long>>()
        val speed = AndroidAutoSpeed(this, { value, at -> samples.add(value to at) }, { now },
            { value, at -> ranges.add(value to at) }, {})

        override fun requestOnce(done: () -> Unit) {
            requests++
            result = done
        }

        override fun add(listener: OnCarDataAvailableListener<Speed>) {
            adds++
            callback = listener
            if (fail) throw SecurityException()
        }

        override fun remove(listener: OnCarDataAvailableListener<Speed>) {
            removes++
            assertSame(callback, listener)
            callback = null
            if (fail) throw IllegalStateException()
        }

        fun send(raw: Float?, at: Long = now, status: Int = CarValue.STATUS_SUCCESS) {
            checkNotNull(callback).onCarDataAvailable(Speed.Builder()
                .setDisplaySpeedMetersPerSecond(CarValue(45f, now, CarValue.STATUS_SUCCESS))
                .setRawSpeedMetersPerSecond(CarValue<Float>(raw, at, status)).build())
        }
    }

    @Suppress("DEPRECATION")
    @Test fun projectedPermissionDeclared() {
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val info = ctx.packageManager.getPackageInfo(ctx.packageName, PackageManager.GET_PERMISSIONS)
        assertTrue("com.google.android.gms.permission.CAR_SPEED" in info.requestedPermissions.orEmpty())
    }

    @Test fun rawMagnitudeAndEventTimeOnly() {
        val host = Fake()
        with(host) {
            repeat(3) { speed.sync(true) }
            assertEquals(1, adds)
            assertEquals(0, requests)
            send(8.5f, 7801)
            send(1f, 7801) // duplicate
            send(40f, 7799) // old
            send(-1.5f, 9550)
            send(0f, 9750)
            assertEquals(listOf(8.5 to 7801L, 1.5 to 9550L, 0.0 to 9750L), samples)
            send(null, 9850, CarValue.STATUS_UNAVAILABLE)
            assertNull(samples.last().first)
            send(1f, 9800)
            assertNull(samples.last().first)
            send(4f, 9900)
            assertEquals(4.0 to 9900L, samples.last())
            speed.close()
            assertNull(samples.last().first)
        }
    }

    @Test fun staleUnknownOrInvalidRawNeverSubstitutesDisplaySpeed() {
        with(Fake()) {
            speed.sync(false)
            send(10f, now - 2200)
            send(10f, now + 1)
            send(10f, 0L)
            send(Float.NaN)
            send(Float.POSITIVE_INFINITY)
            send(-999f)
            send(null)
            send(22f, now, CarValue.STATUS_UNKNOWN)
            send(22f, now, CarValue.STATUS_UNIMPLEMENTED)
            assertEquals(9, samples.size)
            assertTrue(samples.all { it.first == null })
            now += 1
            send(2f)
            assertEquals(2.0 to now, samples.last())
        }
    }

    @Test fun delayedFaultDoesNotBlockTheNextGoodHostMeasurement() {
        with(Fake()) {
            speed.sync(false)
            send(8f, 9000L)
            send(null, 9200L, CarValue.STATUS_UNAVAILABLE)
            send(7f, 9400L)
            val state = VehicleReadings()
            for ((value, at) in samples) state.put(value, at, now)
            assertEquals(7.0, state.speed(now)!!, 0.0)
            speed.close()
        }
    }

    @Test fun permissionOnlyWithLocationInResumedHostAndNeverReprompt() {
        with(Fake()) {
            allowed = false
            located = false
            speed.sync(true)
            located = true
            speed.sync(false)
            assertEquals(0, requests)
            speed.sync(true)
            result!!.invoke() // denied
            repeat(3) { speed.sync(true) }
            assertEquals(1, requests)
            assertEquals(0, adds)
            allowed = true // granted later from settings
            speed.sync(false)
            send(5f)
            val previous = callback!!
            allowed = false
            send(8f)
            assertNull(samples.last().first)
            assertEquals(1, removes)
            speed.sync(true)
            assertEquals(1, requests)
            allowed = true
            speed.sync(false)
            now += 5
            send(7f)
            previous.onCarDataAvailable(Speed.Builder().build())
            assertEquals(7.0 to now, samples.last())
            located = false
            speed.sync(true)
            assertNull(samples.last().first)
            assertEquals(2, removes)
        }
    }

    @Test fun grantsAndCallbacksHaveNoEffectAfterDisconnect() {
        with(Fake()) {
            allowed = false
            speed.sync(true)
            speed.close()
            allowed = true
            result!!.invoke()
            speed.sync(true)
            assertEquals(0, adds)
        }
        with(Fake()) {
            allowed = false
            speed.sync(true)
            allowed = true
            result!!.invoke()
            val old = callback!!
            send(9f)
            speed.close()
            speed.close()
            old.onCarDataAvailable(Speed.Builder().build())
            assertEquals(1, removes)
            assertEquals(2, samples.size)
            assertNull(samples.last().first)
        }
    }

    @Test fun unsupportedHostAndPartialRegistrationAreSafe() {
        with(Fake()) {
            supported = false
            allowed = false
            speed.sync(true)
            assertEquals(0, requests)
            assertEquals(0, adds)
        }
        with(Fake()) {
            fail = true
            repeat(4) { speed.sync(true) }
            speed.close()
            assertEquals(1, adds)
            assertEquals(1, removes)
            assertNull(callback)
            assertNull(samples.last().first)
        }
    }

    @Test fun projectedRangeIsIndependentOfSpeedAndFuelPercent() {
        with(Fake()) {
            allowed = false
            speed.sync(true)
            val old = energy!!
            val level = EnergyLevel.Builder().setRangeRemainingMeters(
                CarValue(32100f, 9100, CarValue.STATUS_SUCCESS)).build()
            old.onCarDataAvailable(level)
            assertEquals(32100.0 to 9100L, ranges.last())
            old.onCarDataAvailable(EnergyLevel.Builder().setFuelPercent(
                CarValue(63f, 9200, CarValue.STATUS_SUCCESS)).build())
            assertNull(ranges.last().first)
            energyAllowed = false
            speed.sync(false)
            assertNull(energy)
            old.onCarDataAvailable(level)
            assertNull(ranges.last().first)
            speed.close()
        }
        val electric = EnergyProfile.FUEL_TYPE_ELECTRIC
        val petrol = EnergyProfile.FUEL_TYPE_UNLEADED
        assertEquals(true, AndroidAutoSpeed.electric(listOf(electric)))
        assertEquals(false, AndroidAutoSpeed.electric(listOf(petrol)))
        assertNull(AndroidAutoSpeed.electric(listOf(petrol, electric)))
        assertNull(AndroidAutoSpeed.electric(listOf(EnergyProfile.FUEL_TYPE_UNKNOWN)))
    }
}
