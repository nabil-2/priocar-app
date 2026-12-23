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
 * no test receivers or other entry points in the production APK.
 * -e vehicleReplay true simulates PQ over USB alongside an Android Auto
 * range reading for 28 seconds, then disconnects for 7 seconds. */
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
        @Suppress("UNCHECKED_CAST")
        val link = vehicle.field("bus").field("linked") as (Boolean?) -> Unit
        try {
            inst.runOnMainSync {
                vehicle.project(true)
                VehicleInputs.autoElectric(false)
                VehicleInputs.autoRange(184000.0, SystemClock.elapsedRealtime())
            }
            val decoder = PqSignals()
            val start = SystemClock.elapsedRealtime()
            var sequence = 0
            var last = 0L
            while (SystemClock.elapsedRealtime() - start < 28000L) {
                val now = SystemClock.elapsedRealtime()
                decoder.accept(0x4a0, ByteArray(8), now)
                decoder.accept(0x1a0, ByteArray(8).apply { this[7] = (sequence++ and 15).toByte() }, now)
                // Stationary, driver door open, left flasher, low beams and brakes.
                decoder.accept(0x390, byteArrayOf(0,0,1,0,4,0,1,8), now)
                val count = ((sequence and 15) shl 4).toByte()
                decoder.accept(0x4a8, byteArrayOf(0,0,0,0,0,0,count,count), now)
                val sample = decoder.sample(now)
                if (sample != null && now - last >= 170L) {
                    inst.runOnMainSync {
                        link(true)
                        received("USB", sample)
                    }
                    last = now
                }
                SystemClock.sleep(20)
            }
            inst.runOnMainSync {
                assertEquals("USB", vehicle.status()["speedSource"])
                assertEquals(13, vehicle.status()["lights"])
                assertEquals(true, vehicle.status()["night"])
                assertEquals(1, vehicle.status()["doors"])
                assertEquals(1, vehicle.status()["indicators"])
                assertEquals(0.0, vehicle.status()["yaw"] as Double, 0.00001)
                assertEquals(184000.0, vehicle.status()["range"])
                assertEquals(false, vehicle.status()["electric"])
                assertEquals(true, vehicle.status()["linked"])
                received(null, null)
                link(false)
                vehicle.project(false)
                assertEquals(false, vehicle.status()["linked"])
                for (key in listOf("doors", "indicators", "yaw", "range", "electric")) {
                    assertNull(key, vehicle.status()[key])
                }
                assertNull(vehicle.status()["speedSource"])
                assertNull(vehicle.status()["lights"])
                assertNull(vehicle.status()["reverse"])
            }
            SystemClock.sleep(7000)
        } finally {
            inst.runOnMainSync {
                received(null, null)
                link(null)
                vehicle.project(false)
                activity.finish()
            }
        }
    }
}
