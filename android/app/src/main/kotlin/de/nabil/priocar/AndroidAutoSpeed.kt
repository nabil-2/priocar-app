package de.nabil.priocar

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PermissionInfo
import android.os.SystemClock
import androidx.car.app.CarContext
import androidx.car.app.hardware.CarHardwareManager
import androidx.car.app.hardware.common.CarValue
import androidx.car.app.hardware.common.OnCarDataAvailableListener
import androidx.car.app.hardware.info.CarInfo
import androidx.car.app.hardware.info.Speed
import androidx.core.content.ContextCompat
import kotlin.math.abs

/** One main-thread subscription for the projection's centre session. Cluster
 * sessions, the standalone phone and native Automotive use no such channel. */
internal class AndroidAutoSpeed(
    private val host: Host,
    private val output: (Double?, Long) -> Unit,
    private val clock: () -> Long
) {
    constructor(car: CarContext) : this(ProjectedHost(car),
        { value, at -> VehicleInputs.autoSpeed(value, at) }, SystemClock::elapsedRealtime)

    internal interface Host {
        val supported: Boolean
        val located: Boolean
        val allowed: Boolean
        fun requestOnce(done: () -> Unit)
        fun add(listener: OnCarDataAvailableListener<Speed>)
        fun remove(listener: OnCarDataAvailableListener<Speed>)
    }

    private class ProjectedHost(private val car: CarContext) : Host {
        private val info: CarInfo? by lazy {
            try {
                if (car.carAppApiLevel < 3 ||
                    car.packageManager.hasSystemFeature(PackageManager.FEATURE_AUTOMOTIVE)) null
                else car.getCarService(CarHardwareManager::class.java).carInfo
            } catch (_: RuntimeException) { null }
        }

        override val supported get() = info != null
        override val located get() = car.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        override val allowed get() = car.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED

        @Suppress("DEPRECATION")
        override fun requestOnce(done: () -> Unit) {
            // Some phones have no provider for this permission. A signature
            // permission cannot be granted by the user either.
            val declaration = try {
                car.packageManager.getPermissionInfo(PERMISSION, 0)
            } catch (_: PackageManager.NameNotFoundException) { return }
            if (declaration.protectionLevel and PermissionInfo.PROTECTION_MASK_BASE !=
                PermissionInfo.PROTECTION_DANGEROUS) return
            val prefs = car.getSharedPreferences("projected-speed", Context.MODE_PRIVATE)
            if (prefs.getBoolean("asked", false)) return
            // Persist first. The host may suppress the request when unsafe
            // or destroy this session without delivering a result.
            prefs.edit().putBoolean("asked", true).apply()
            car.requestPermissions(listOf(PERMISSION)) { _, _ -> done() }
        }

        override fun add(listener: OnCarDataAvailableListener<Speed>) {
            checkNotNull(info).addSpeedListener(ContextCompat.getMainExecutor(car), listener)
        }

        override fun remove(listener: OnCarDataAvailableListener<Speed>) {
            info?.removeSpeedListener(listener)
        }
    }

    private var listener: OnCarDataAvailableListener<Speed>? = null
    private var asked = false
    private var failed = false
    private var closed = false
    private var latest = 0L

    /** Recheck on projection frames so a later permission grant in Settings
     * works even if the request callback never ran. No polling job is needed. */
    fun sync(mayAsk: Boolean) {
        if (closed || !host.supported) return
        val located = host.located
        if (!located || !host.allowed) {
            detach()
            failed = false
            if (located && mayAsk && !asked) {
                asked = true
                try { host.requestOnce { sync(false) } } catch (_: RuntimeException) {
                    // A host can reject permission requests. Leave GPS active.
                }
            }
            return
        }
        if (listener != null || failed) return
        asked = true
        val current = object : OnCarDataAvailableListener<Speed> {
            override fun onCarDataAvailable(data: Speed) {
                if (closed || listener !== this) return
                if (!host.located || !host.allowed) {
                    detach()
                    return
                }
                accept(data.rawSpeedMetersPerSecond)
            }
        }
        listener = current
        try {
            host.add(current)
        } catch (_: RuntimeException) {
            // AndroidX retains the listener before asking the remote host.
            // Remove it even if the host rejected that subscription.
            failed = true
            detach()
        }
    }

    private fun accept(raw: CarValue<Float>) {
        val now = clock()
        val at = raw.timestampMillis
        if (at > 0L && at < latest) return
        if (at <= 0L || at > now || now - at >= VehicleReadings.MAX_AGE) {
            output(null, now)
            return
        }
        val value = raw.value?.toDouble()?.let { abs(it) }
        if (raw.status != CarValue.STATUS_SUCCESS || value == null || value !in 0.0..(350.0 / 3.6)) {
            latest = at
            output(null, now)
            return
        }
        if (latest == at) return
        latest = at
        // Reverse motion is still motion. Never use the dashboard display
        // speed or the arrival time of a delayed / repeated event.
        output(value, at)
    }

    private fun detach() {
        val current = listener ?: return
        listener = null
        try { host.remove(current) } catch (_: RuntimeException) {
            // The old host may already be gone.
        }
        output(null, clock())
    }

    fun close() {
        if (closed) return
        closed = true
        detach()
    }

    companion object {
        const val PERMISSION = "com.google.android.gms.permission.CAR_SPEED"
    }
}
