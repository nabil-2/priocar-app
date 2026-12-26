package de.nabil.priocar

import android.provider.AlarmClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ParkingReminderTest {
    @Test fun passesOnlyTimerFieldsWithoutOpeningAnAlarmInTheTest() {
        for (invalid in listOf(null, -60, 0, 86401)) assertNull(ParkingReminder.timer(invalid))
        assertFalse(ParkingReminder.open(null, 60))
        val intent = requireNotNull(ParkingReminder.timer(1800))
        assertEquals(AlarmClock.ACTION_SET_TIMER, intent.action)
        assertEquals(1800, intent.getIntExtra(AlarmClock.EXTRA_LENGTH, -1))
        assertEquals("Rückweg zum Auto", intent.getStringExtra(AlarmClock.EXTRA_MESSAGE))
        assertFalse(intent.getBooleanExtra(AlarmClock.EXTRA_SKIP_UI, true))
        assertEquals(3, intent.extras!!.size())
        assertNull(intent.data)
    }
}
