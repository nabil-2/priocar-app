package de.nabil.priocar

import android.app.Activity
import android.content.Intent
import android.provider.AlarmClock

internal object ParkingReminder {
    fun timer(seconds: Int?): Intent? {
        if (seconds == null || seconds !in 1..86400) return null
        return Intent(AlarmClock.ACTION_SET_TIMER).apply {
            putExtra(AlarmClock.EXTRA_LENGTH, seconds)
            putExtra(AlarmClock.EXTRA_MESSAGE, "Rückweg zum Auto")
            putExtra(AlarmClock.EXTRA_SKIP_UI, false)
        }
    }

    fun open(phone: Activity?, seconds: Int?): Boolean {
        if (phone == null || phone.isFinishing) return false
        val request = timer(seconds) ?: return false
        return try {
            phone.startActivity(request)
            true
        } catch (_: RuntimeException) {
            false
        }
    }
}
