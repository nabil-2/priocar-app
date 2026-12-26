package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PositionCheckTest {
    @Test fun comparesHorizontalFixesWithoutLeakingCoordinates() {
        val window = ProbeWindow(1000L, antenna = 1.0)
        val a = PositionCheck.Fix(1010L, 53.55, 10.0, 5.0, 0.0)
        window.position.add(true, a, 1020L)
        window.position.add(false, a, 1020L)
        val report = window.snapshot(1020L)["position"] as Map<*, *>
        check(report["status"] == "duplicate")
        check(!report.containsKey("accuracy"))
        check(!report.containsKey("latitude"))
        check(!report.containsKey("longitude"))
        check(window.position.snapshot(4010L)["status"] == "none")
    }
}
