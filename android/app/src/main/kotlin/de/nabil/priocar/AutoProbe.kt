package de.nabil.priocar

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.car.app.CarContext
import androidx.car.app.hardware.CarHardwareManager
import androidx.car.app.hardware.common.CarValue
import androidx.car.app.hardware.common.OnCarDataAvailableListener
import androidx.car.app.hardware.info.*
import java.util.concurrent.Executor

/** Created only by the authenticated centre projection. Speed and range
 * are observed through the existing subscriptions without a second request. */
internal class AutoProbe(private val car: CarContext) {
    companion object {
        const val MILEAGE = "com.google.android.gms.permission.CAR_MILEAGE"
        private const val SPEED = "com.google.android.gms.permission.CAR_SPEED"
        private const val ENERGY = "com.google.android.gms.permission.CAR_FUEL"
        private const val GPS = Manifest.permission.ACCESS_FINE_LOCATION
        private val keys = listOf("speed", "range", "mileage", "profile", "connector", "model",
            "location", "gyro", "accel", "compass")
        private var current: AutoProbe? = null
        fun logging() = current?.distanceListener != null
        fun enableDistance(send: (Map<String, Any>?) -> Unit) = current?.distance(send) == true
        fun disableDistance() { current?.stopDistance() }

        fun identify(done: (Map<String, Any>?) -> Unit) {
            val owner = current
            if (owner == null || owner.car.carAppApiLevel < 3) {
                done(null)
                return
            }
            var waiting = true
            val timeout = Runnable {
                if (waiting) {
                    waiting = false
                    done(null)
                }
            }
            owner.main.postDelayed(timeout, 7000)
            try {
                owner.car.getCarService(CarHardwareManager::class.java).carInfo.fetchModel(owner.executor) { data ->
                    if (waiting) {
                        waiting = false
                        owner.main.removeCallbacks(timeout)
                        val facts = mutableMapOf<String, Any>()
                        fun field(key: String, raw: CarValue<*>) {
                            if (raw.status == CarValue.STATUS_SUCCESS) raw.value?.let { facts[key] = it }
                        }
                        field("make", data.manufacturer)
                        field("model", data.name)
                        field("year", data.year)
                        done(if (owner === current) facts else null)
                    }
                }
            } catch (_: RuntimeException) {
                owner.main.removeCallbacks(timeout)
                timeout.run()
            }
        }
        fun attach(test: ProbeWindow): () -> Unit {
            val owner = current
            if (owner == null) {
                for (id in keys) test.state("auto.$id", "disconnected")
                return {}
            }
            return owner.subscribe(test)
        }
        fun requestMileage(): Boolean {
            val owner = current ?: return false
            if (owner.car.carAppApiLevel < 3 || owner.granted(MILEAGE)) return false
            return try {
                owner.car.requestPermissions(listOf(MILEAGE)) { _, _ -> Unit }
                true
            } catch (_: RuntimeException) { false }
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val executor = Executor { main.post(it) }
    private var window: ProbeWindow? = null
    private val listeners = mutableListOf<() -> Unit>()

    init {
        current?.close()
        current = this
    }

    private fun granted(permission: String) = car.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun report(test: ProbeWindow, key: String, raw: CarValue<*>, permission: String? = null) {
        if (window !== test || current !== this) return
        val id = "auto.$key"
        if (permission != null && !granted(permission)) {
            test.state(id, "denied")
            return
        }
        when {
            raw.status == CarValue.STATUS_UNIMPLEMENTED -> test.state(id, "unsupported")
            raw.status != CarValue.STATUS_SUCCESS || raw.value == null -> test.state(id, "unavailable")
            else -> test.record(id, raw.timestampMillis, SystemClock.elapsedRealtime())
        }
    }

    fun speed(value: CarValue<Float>) { window?.let { report(it, "speed", value, SPEED) } }
    fun range(value: CarValue<Float>) { window?.let { report(it, "range", value, ENERGY) } }

    private fun subscribe(test: ProbeWindow): () -> Unit {
        detach()
        window = test
        val hardware = try {
            if (car.carAppApiLevel < 3 || car.packageManager.hasSystemFeature(PackageManager.FEATURE_AUTOMOTIVE)) null
            else car.getCarService(CarHardwareManager::class.java)
        } catch (_: RuntimeException) { null }
        if (hardware == null) {
            keys.forEach { test.state("auto.$it", "unsupported") }
            return { if (window === test) detach() }
        }
        fun bind(key: String, permission: String? = null, action: () -> Unit) {
            val id = "auto.$key"
            if (permission != null && !granted(permission)) {
                test.state(id, "denied")
                return
            }
            test.state(id, "waiting")
            try {
                action()
            } catch (_: SecurityException) {
                test.state(id, "denied")
            } catch (_: UnsupportedOperationException) {
                test.state(id, "unsupported")
            } catch (_: RuntimeException) {
                test.state(id, "unavailable")
            }
        }
        bind("speed", SPEED) { if (!granted(GPS)) test.state("auto.speed", "denied") }
        bind("range", ENERGY) { if (!granted(GPS)) test.state("auto.range", "denied") }
        bind("model") {
            hardware.carInfo.fetchModel(executor) { model ->
                val fields = listOf(model.manufacturer, model.name, model.year)
                report(test, "model", fields.firstOrNull { it.status == CarValue.STATUS_SUCCESS && it.value != null }
                    ?: fields.first())
            }
        }
        bind("profile", ENERGY) {
            hardware.carInfo.fetchEnergyProfile(executor) { profile ->
                report(test, "profile", profile.fuelTypes, ENERGY)
                report(test, "connector", profile.evConnectorTypes, ENERGY)
            }
        }
        test.copyState("auto.profile", "auto.connector")
        bind("mileage", MILEAGE) {
            val sub = OnCarDataAvailableListener<Mileage> { report(test, "mileage", it.odometerInKilometers, MILEAGE) }
            listeners.add { hardware.carInfo.removeMileageListener(sub) }
            hardware.carInfo.addMileageListener(executor, sub)
        }
        val rate = CarSensors.UPDATE_RATE_NORMAL
        bind("location", GPS) {
            val sub = OnCarDataAvailableListener<CarHardwareLocation> { data ->
                val raw = data.location
                report(test, "location", raw, GPS)
                if (window === test && current === this && granted(GPS) && raw.status == CarValue.STATUS_SUCCESS) {
                    raw.value?.let { test.capture(it, phone = false, stamp = raw.timestampMillis) }
                        ?: test.position.clear(false)
                } else if (window === test) test.position.clear(false)
            }
            listeners.add { hardware.carSensors.removeCarHardwareLocationListener(sub) }
            hardware.carSensors.addCarHardwareLocationListener(rate, executor, sub)
        }
        bind("accel") {
            val sub = OnCarDataAvailableListener<Accelerometer> { report(test, "accel", it.forces) }
            listeners.add { hardware.carSensors.removeAccelerometerListener(sub) }
            hardware.carSensors.addAccelerometerListener(rate, executor, sub)
        }
        bind("gyro") {
            val sub = OnCarDataAvailableListener<Gyroscope> { report(test, "gyro", it.rotations) }
            listeners.add { hardware.carSensors.removeGyroscopeListener(sub) }
            hardware.carSensors.addGyroscopeListener(rate, executor, sub)
        }
        bind("compass") {
            val sub = OnCarDataAvailableListener<Compass> { report(test, "compass", it.orientations) }
            listeners.add { hardware.carSensors.removeCompassListener(sub) }
            hardware.carSensors.addCompassListener(rate, executor, sub)
        }
        return { if (window === test) detach() }
    }

    private fun detach() {
        window = null
        listeners.forEach { runCatching { it() } }
        listeners.clear()
    }

    private var distanceListener: OnCarDataAvailableListener<Mileage>? = null
    private var destination: ((Map<String, Any>?) -> Unit)? = null

    private fun stopDistance() {
        val old = distanceListener ?: return
        distanceListener = null
        runCatching { car.getCarService(CarHardwareManager::class.java).carInfo.removeMileageListener(old) }
        destination?.invoke(null)
        destination = null
    }

    private fun distance(send: (Map<String, Any>?) -> Unit): Boolean {
        if (car.carAppApiLevel < 3 || !granted(MILEAGE)) return false
        stopDistance()
        val sub = object : OnCarDataAvailableListener<Mileage> {
            override fun onCarDataAvailable(data: Mileage) {
                if (current !== this@AutoProbe || distanceListener !== this) return
                if (!granted(MILEAGE)) {
                    stopDistance()
                    return
                }
                val item = data.odometerInKilometers
                val km = item.value?.toDouble()
                val age = SystemClock.elapsedRealtime() - item.timestampMillis
                if (item.status != CarValue.STATUS_SUCCESS || km == null || km !in 0.0..10_000_000.0 ||
                    item.timestampMillis <= 0 || age !in 0L..3000L) {
                    send(null)
                    return
                }
                send(mapOf("time" to System.currentTimeMillis() - age, "km" to km))
            }
        }
        distanceListener = sub
        destination = send
        return try {
            car.getCarService(CarHardwareManager::class.java).carInfo.addMileageListener(executor, sub)
            true
        } catch (_: RuntimeException) {
            stopDistance()
            false
        }
    }

    fun close() {
        stopDistance()
        if (current === this) current = null
        window?.position?.clear(false)
        window?.let { test -> keys.forEach { test.state("auto.$it", "disconnected") } }
        detach()
    }
}
