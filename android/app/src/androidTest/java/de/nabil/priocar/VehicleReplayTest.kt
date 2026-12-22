package de.nabil.priocar

import android.content.Intent
import android.os.Build
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Optional capture on the isolated emulator. Open Fahrzeugdaten while the
 * test is running. Uses the real decoder and normal UI, no physical bus,
 * no test receivers or other entry points in the production APK. */
@RunWith(AndroidJUnit4::class)
class VehicleReplayTest {
    private fun Any.field(key: String) = javaClass.getDeclaredField(key)
        .apply { isAccessible = true }.get(this)!!

    @Test fun showInputAndLoss() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("vehicleReplay") == "true")
        assumeTrue(Build.HARDWARE == "ranchu" || Build.HARDWARE == "goldfish")
        val inst = InstrumentationRegistry.getInstrumentation()
        val app = inst.targetContext
        val activity = inst.startActivitySync(Intent(app, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        val vehicle = activity.field("runtime").field("device").field("vehicle") as VehicleInputs
        @Suppress("UNCHECKED_CAST")
        val received = vehicle.field("bus").field("changed") as (String?, PqSignals.Sample?) -> Unit
        try {
            val decoder = PqSignals()
            val start = SystemClock.elapsedRealtime()
            var sequence = 0
            var last = 0L
            while (SystemClock.elapsedRealtime() - start < 28000L) {
                val now = SystemClock.elapsedRealtime()
                decoder.accept(0x4a0, ByteArray(8), now)
                decoder.accept(0x1a0, ByteArray(8).apply { this[7] = (sequence++ and 15).toByte() }, now)
                decoder.accept(0x390, byteArrayOf(0,0,0,0,0,0,1,8), now)
                val sample = decoder.sample(now)
                if (sample != null && now - last >= 170L) {
                    inst.runOnMainSync { received("USB", sample) }
                    last = now
                }
                SystemClock.sleep(20)
            }
            inst.runOnMainSync {
                assertEquals("USB", vehicle.status()["speedSource"])
                assertEquals(12, vehicle.status()["lights"])
                received(null, null)
                assertNull(vehicle.status()["speedSource"])
                assertNull(vehicle.status()["lights"])
                assertNull(vehicle.status()["reverse"])
            }
            SystemClock.sleep(7000)
        } finally {
            inst.runOnMainSync { activity.finish() }
        }
    }
}
