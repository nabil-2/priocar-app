package de.nabil.priocar

import android.app.Activity
import android.car.Car
import android.car.VehicleGear
import android.car.VehiclePropertyIds.GEAR_SELECTION
import android.car.VehiclePropertyIds.NIGHT_MODE
import android.car.VehiclePropertyIds.PERF_VEHICLE_SPEED
import android.car.VehiclePropertyIds.RANGE_REMAINING
import android.car.drivingstate.CarUxRestrictionsManager
import android.car.hardware.CarPropertyValue
import android.car.hardware.property.CarPropertyManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import androidx.annotation.RequiresApi
import kotlin.math.abs

/** Android Automotive OS only. A regular radio is free to provide location
 * and navigation keys without having this system service installed. */
@RequiresApi(29)
@Suppress("DEPRECATION") // Fixed-rate speed updates are required, including at a standstill.
internal class AutomotivePort(
    private val app: Context,
    private val events: VehiclePort.Events
) : VehiclePort {
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("PrioCarProperties").apply { start() }
    private val worker = Handler(thread.looper)
    private var screen: Activity? = null
    private var started = false
    @Volatile private var closed = false
    // These fields are confined to the worker. Binder calls never block a map frame.
    private var service: Car? = null
    private var manager: CarPropertyManager? = null
    private var listener: CarPropertyManager.CarPropertyEventCallback? = null
    private var speedSubscribed = false
    private var rangeSubscribed = false

    override fun resume(activity: Activity) {
        screen = activity
        if (started) {
            worker.post { configureProperties() }
            return
        }
        started = true
        worker.post {
            if (closed) return@post
            service = runCatching {
                Car.createCar(app, worker, Car.CAR_WAIT_TIMEOUT_DO_NOT_WAIT) { car, ready ->
                    worker.post { if (!closed) connected(car, ready) }
                }
            }.getOrNull()
        }
    }

    private fun connected(car: Car, ready: Boolean) {
        unsubscribe()
        main.post {
            events.range(null, 0)
            events.speed(null, 0)
            events.reverse(null)
            events.night(null)
            if (!ready) events.connected(false)
        }
        if (!ready) return
        val source = runCatching {
            car.getCarManager(Car.PROPERTY_SERVICE) as? CarPropertyManager
        }.getOrNull() ?: return
        val sink = object : CarPropertyManager.CarPropertyEventCallback {
            override fun onChangeEvent(event: CarPropertyValue<*>) {
                if (closed || listener !== this || event.areaId != 0) return
                val value = if (event.status == CarPropertyValue.STATUS_AVAILABLE) event.value else null
                deliver(event.propertyId, value, event.timestamp / 1_000_000L)
            }
            override fun onErrorEvent(id: Int, area: Int) {
                if (!closed && listener === this && area == 0) deliver(id, null, 0)
            }
        }
        manager = source
        listener = sink
        main.post { events.connected(true) }
        // Some cars expose only one of these. Failure on one property is local.
        for (id in intArrayOf(GEAR_SELECTION, NIGHT_MODE)) {
            runCatching { source.registerCallback(sink, id, CarPropertyManager.SENSOR_RATE_ONCHANGE) }
        }
        configureProperties()
    }

    private fun configureProperties() {
        val source = manager ?: return
        val sink = listener ?: return
        if (closed) return
        val speedAllowed = app.checkSelfPermission(Car.PERMISSION_SPEED) == PackageManager.PERMISSION_GRANTED
        val rangeAllowed = app.checkSelfPermission(Car.PERMISSION_ENERGY) == PackageManager.PERMISSION_GRANTED
        if (speedAllowed) {
            if (!speedSubscribed) speedSubscribed = runCatching {
                source.registerCallback(sink, PERF_VEHICLE_SPEED, CarPropertyManager.SENSOR_RATE_UI)
            }.getOrDefault(false)
        } else if (speedSubscribed) {
            speedSubscribed = false
            runCatching { source.unregisterCallback(sink, PERF_VEHICLE_SPEED) }
            main.post { events.speed(null, 0) }
        }
        if (rangeAllowed) {
            if (!rangeSubscribed) rangeSubscribed = runCatching {
                source.registerCallback(sink, RANGE_REMAINING, CarPropertyManager.SENSOR_RATE_ONCHANGE)
            }.getOrDefault(false)
        } else if (rangeSubscribed) {
            rangeSubscribed = false
            runCatching { source.unregisterCallback(sink, RANGE_REMAINING) }
            main.post { events.range(null, 0) }
        }
        if (speedAllowed && rangeAllowed) return
        val unrestricted = runCatching {
            val ux = service?.getCarManager(Car.CAR_UX_RESTRICTION_SERVICE) as? CarUxRestrictionsManager
            ux?.currentCarUxRestrictions?.isRequiresDistractionOptimization == false
        }.getOrDefault(false)
        if (!unrestricted) return
        main.post {
            val activity = screen ?: return@post
            if (closed || activity.isFinishing || activity.isDestroyed || !activity.hasWindowFocus()) return@post
            val prefs = app.getSharedPreferences("vehicle-access", Context.MODE_PRIVATE)
            val missing = mutableListOf<String>()
            val edit = prefs.edit()
            if (!speedAllowed && !prefs.getBoolean("local-speed-requested", false)) {
                missing.add(Car.PERMISSION_SPEED)
                edit.putBoolean("local-speed-requested", true)
            }
            if (!rangeAllowed && !prefs.getBoolean("local-range-requested", false)) {
                missing.add(Car.PERMISSION_ENERGY)
                edit.putBoolean("local-range-requested", true)
            }
            if (missing.isNotEmpty()) runCatching {
                activity.requestPermissions(missing.toTypedArray(), 526)
                edit.apply()
            }
        }
    }

    private fun deliver(id: Int, value: Any?, millis: Long) {
        when (id) {
            PERF_VEHICLE_SPEED -> {
                val speed = (value as? Float)?.let { abs(it.toDouble()) }
                main.post { events.speed(speed, millis) }
            }
            RANGE_REMAINING -> {
                val metres = (value as? Float)?.toDouble()
                main.post { events.range(metres, millis) }
            }
            GEAR_SELECTION -> {
                val gear = (value as? Int)?.takeIf { it != VehicleGear.GEAR_UNKNOWN }
                main.post { events.reverse(gear?.let { it == VehicleGear.GEAR_REVERSE }) }
            }
            NIGHT_MODE -> main.post { events.night(value as? Boolean) }
        }
    }

    private fun unsubscribe() {
        listener?.let { sink -> runCatching { manager?.unregisterCallback(sink) } }
        manager = null
        listener = null
        rangeSubscribed = false
        speedSubscribed = false
    }

    override fun close() {
        screen = null
        closed = true
        worker.post {
            unsubscribe()
            runCatching { service?.disconnect() }
            service = null
            thread.quitSafely()
        }
    }
}
