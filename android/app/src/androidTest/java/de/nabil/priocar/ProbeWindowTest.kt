package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ProbeWindowTest {
    @Test fun timingRejectsDelayedDuplicatesAndNeverInventsSamples() {
        val window = ProbeWindow(1_000L)
        window.record("speed", 1000, 1002)
        window.record("speed", 1000, 1350)
        window.record("speed", 2000, 1999)
        window.record("speed", 2000, 2004)
        window.record("speed", 5000, 7400)
        window.record("speed", 70000, 70000)
        val row = (window.snapshot(71000)["rows"] as List<*>).single() as Map<*, *>
        assertEquals(3, row["timed"])
        assertEquals(1, row["invalid"])
        assertEquals(1, row["repeated"])
        assertEquals(1, row["stale"])
        assertEquals(1, row["gaps"])
        assertEquals(2000.0, row["interval"])
        assertEquals(2400L, row["latency95"])
    }

    @Test fun readsActualPermissionFromInstalledPackage() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        for (permission in listOf(android.Manifest.permission.ACCESS_FINE_LOCATION,
            AutoProbe.MILEAGE, "com.google.android.gms.permission.CAR_SPEED",
            "com.google.android.gms.permission.CAR_FUEL")) {
            val granted = context.packageManager.checkPermission(permission, context.packageName) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
            assertEquals(granted, VehicleProbe.allowed(context, permission))
        }
    }
}
