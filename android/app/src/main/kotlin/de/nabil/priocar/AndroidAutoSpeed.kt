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
import androidx.car.app.hardware.info.EnergyLevel
import androidx.car.app.hardware.info.EnergyProfile
import androidx.core.content.ContextCompat
import kotlin.math.abs

/** One main-thread subscription for the projection's centre session. Cluster
 * sessions, the standalone phone and native Automotive use no such channel. */
internal class AndroidAutoSpeed(
    private val host: Host,
    private val output: (Double?, Long) -> Unit,
    private val clock: () -> Long,
    private val rangeOutput: (Double?, Long) -> Unit = { metres, at -> VehicleInputs.autoRange(metres, at) },
    private val electricOutput: (Boolean?) -> Unit = { VehicleInputs.autoElectric(it) }
) {
    constructor(car: CarContext) : this(ProjectedHost(car),
        { value, at -> VehicleInputs.autoSpeed(value, at) }, SystemClock::elapsedRealtime) {
        probe = AutoProbe(car)
    }

    private var probe: AutoProbe? = null

    internal interface Host {
        val energyAllowed: Boolean get() = false
        fun addEnergy(listener: OnCarDataAvailableListener<EnergyLevel>) {}
        fun profile(listener: OnCarDataAvailableListener<EnergyProfile>) {}
        fun removeEnergy(listener: OnCarDataAvailableListener<EnergyLevel>) {}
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

        override val energyAllowed get() = car.checkSelfPermission(ENERGY) == PackageManager.PERMISSION_GRANTED

        @Suppress("DEPRECATION")
        override fun requestOnce(done: () -> Unit) {
            val prefs = car.getSharedPreferences("projected-speed", Context.MODE_PRIVATE)
            val edit = prefs.edit()
            val missing = mutableListOf<String>()
            for ((permission, key) in listOf(PERMISSION to "asked", ENERGY to "asked-range")) {
                if (prefs.getBoolean(key, false) ||
                    car.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) continue
                val declaration = try {
                    car.packageManager.getPermissionInfo(permission, 0)
                } catch (_: PackageManager.NameNotFoundException) { continue }
                if (declaration.protectionLevel and PermissionInfo.PROTECTION_MASK_BASE !=
                    PermissionInfo.PROTECTION_DANGEROUS) continue
                missing.add(permission)
                edit.putBoolean(key, true)
            }
            if (missing.isEmpty()) return
            // The host may suppress unsafe requests or close without replying.
            edit.apply()
            car.requestPermissions(missing) { _, _ -> done() }
        }

        override fun addEnergy(listener: OnCarDataAvailableListener<EnergyLevel>) {
            checkNotNull(info).addEnergyLevelListener(ContextCompat.getMainExecutor(car), listener)
        }

        override fun profile(listener: OnCarDataAvailableListener<EnergyProfile>) {
            checkNotNull(info).fetchEnergyProfile(ContextCompat.getMainExecutor(car), listener)
        }

        override fun removeEnergy(listener: OnCarDataAvailableListener<EnergyLevel>) {
            info?.removeEnergyLevelListener(listener)
        }

        override fun add(listener: OnCarDataAvailableListener<Speed>) {
            checkNotNull(info).addSpeedListener(ContextCompat.getMainExecutor(car), listener)
        }

        override fun remove(listener: OnCarDataAvailableListener<Speed>) {
            info?.removeSpeedListener(listener)
        }
    }

    private var listener: OnCarDataAvailableListener<Speed>? = null
    private var energy: OnCarDataAvailableListener<EnergyLevel>? = null
    private var energyFailed = false
    private var asked = false
    private var failed = false
    private var closed = false
    private var latest = 0L

    /** Recheck on projection frames so a later permission grant in Settings
     * works even if the request callback never ran. No polling job is needed. */
    fun sync(mayAsk: Boolean) {
        if (closed || !host.supported) return
        val located = host.located
        if (located && mayAsk && !asked) {
            asked = true
            if (!host.allowed || !host.energyAllowed) {
                try { host.requestOnce { sync(false) } } catch (_: RuntimeException) {
                    // A host can reject permission requests. Leave GPS active.
                }
            }
        }
        if (located && host.energyAllowed) attachEnergy() else {
            energyFailed = false
            detachEnergy()
        }
        if (!located || !host.allowed) {
            detach()
            failed = false
            return
        }
        if (listener != null || failed) return
        val current = object : OnCarDataAvailableListener<Speed> {
            override fun onCarDataAvailable(data: Speed) {
                if (closed || listener !== this) return
                if (!host.located || !host.allowed) {
                    detach()
                    return
                }
                probe?.speed(data.rawSpeedMetersPerSecond)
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

    private fun attachEnergy() {
        if (energy != null || energyFailed) return
        val current = object : OnCarDataAvailableListener<EnergyLevel> {
            override fun onCarDataAvailable(data: EnergyLevel) {
                if (closed || energy !== this) return
                if (!host.located || !host.energyAllowed) {
                    detachEnergy()
                    return
                }
                val raw = data.rangeRemainingMeters
                probe?.range(raw)
                val metres = raw.value?.toDouble()?.takeIf { raw.status == CarValue.STATUS_SUCCESS }
                rangeOutput(metres, raw.timestampMillis)
            }
        }
        energy = current
        try {
            host.addEnergy(current)
        } catch (_: RuntimeException) {
            energyFailed = true
            detachEnergy()
            return
        }
        try {
            host.profile { data ->
                if (!closed && energy === current && host.located && host.energyAllowed) {
                    val raw = data.fuelTypes
                    electricOutput(electric(raw.value?.takeIf { raw.status == CarValue.STATUS_SUCCESS }))
                }
            }
        } catch (_: RuntimeException) {
            // The profile is optional even when the range is available.
        }
    }

    private fun detachEnergy() {
        val current = energy ?: return
        energy = null
        runCatching { host.removeEnergy(current) }
        rangeOutput(null, 0)
        electricOutput(null)
    }

    private fun accept(raw: CarValue<Float>) {
        val now = clock()
        val at = raw.timestampMillis
        if (at > 0L && at < latest) return
        if (at <= 0L || at > now || now - at >= VehicleReadings.MAX_AGE) {
            // An untrustworthy timestamp cannot establish a new cutoff
            // against which the next legitimate host measurement is compared.
            output(null, 0)
            return
        }
        val value = raw.value?.toDouble()?.let { abs(it) }
        if (raw.status != CarValue.STATUS_SUCCESS || value == null || value !in 0.0..(350.0 / 3.6)) {
            latest = at
            output(null, at)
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
        output(null, 0)
    }

    fun close() {
        if (closed) return
        closed = true
        probe?.close()
        probe = null
        detachEnergy()
        detach()
    }

    companion object {
        const val ENERGY = "com.google.android.gms.permission.CAR_FUEL"
        fun electric(types: List<Int>?): Boolean? {
            if (types.isNullOrEmpty()) return null
            return when {
                types.all { it == EnergyProfile.FUEL_TYPE_ELECTRIC } -> true
                types.all { it in setOf(EnergyProfile.FUEL_TYPE_UNLEADED, EnergyProfile.FUEL_TYPE_LEADED,
                    EnergyProfile.FUEL_TYPE_DIESEL_1, EnergyProfile.FUEL_TYPE_DIESEL_2,
                    EnergyProfile.FUEL_TYPE_BIODIESEL, EnergyProfile.FUEL_TYPE_E85) } -> false
                else -> null
            }
        }

        const val PERMISSION = "com.google.android.gms.permission.CAR_SPEED"
    }
}
