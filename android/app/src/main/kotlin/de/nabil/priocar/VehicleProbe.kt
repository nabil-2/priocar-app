package de.nabil.priocar

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Voluntary one-minute test. All listeners belong to this window, not to
 * navigation. Never turn a display refresh into another measurement. */
internal class VehicleProbe(
    private val app: Context, messenger: BinaryMessenger,
    private val distance: (Map<String, Any>?) -> Unit,
    private val foreground: () -> Boolean,
    private val inputs: () -> Map<String, Any?>
) {
    private val channel = MethodChannel(messenger, "priocar/vehicle_probe")
    private val main = Handler(Looper.getMainLooper())
    private var running: ProbeWindow? = null
    private var last: Map<String, Any>? = null
    private val cleanup = mutableListOf<() -> Unit>()
    private val expiry = Runnable { stop() }
    private val signals = mapOf(
        Sensor.TYPE_GYROSCOPE to "phone.gyro",
        Sensor.TYPE_ACCELEROMETER to "phone.accel",
        Sensor.TYPE_LIGHT to "phone.light",
        Sensor.TYPE_PRESSURE to "phone.pressure"
    )

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (!foreground() || running != null) {
                        result.error("busy", "Diagnose nicht verfügbar.", null)
                        return@setMethodCallHandler
                    }
                    val bound = (call.arguments as? Number)?.toDouble()?.takeIf { it in 0.0..20.0 }
                    val test = ProbeWindow(SystemClock.elapsedRealtime(), antenna = bound)
                    last = null
                    running = test
                    main.postDelayed(expiry, 60_000)
                    try {
                        listen(test)
                        cleanup.add(AutoProbe.attach(test))
                    } catch (_: RuntimeException) {
                        stop()
                        result.error("setup", "Diagnose konnte nicht starten.", null)
                        return@setMethodCallHandler
                    }
                }
                "identify" -> {
                    if (!foreground()) result.success(null)
                    else AutoProbe.identify { result.success(it) }
                    return@setMethodCallHandler
                }
                "track" -> {
                    if (!foreground() || !AutoProbe.enableDistance(distance)) {
                        result.error("unavailable", "Kein Kilometerstand verfügbar.", null)
                        return@setMethodCallHandler
                    }
                }
                "untrack" -> AutoProbe.disableDistance()
                "mileage" -> {
                    result.success(foreground() && running == null && AutoProbe.requestMileage())
                    return@setMethodCallHandler
                }
                "stop" -> stop()
                "clear" -> { stop(); last = null }
                "read" -> Unit
                else -> { result.notImplemented(); return@setMethodCallHandler }
            }
            val now = SystemClock.elapsedRealtime()
            if (running?.let { now >= it.end } == true) stop()
            val status = inputs()
            result.success(mapOf(
                "tracking" to AutoProbe.logging(),
                "running" to (running != null),
                "report" to (running?.snapshot(now) ?: last),
                "projection" to (status["projected"] == true),
                "automotive" to (status["automotive"] == true),
                "external" to (status["can"] != null),
                "gps" to allowed(Manifest.permission.ACCESS_FINE_LOCATION),
                "speed" to allowed("com.google.android.gms.permission.CAR_SPEED"),
                "fuel" to allowed("com.google.android.gms.permission.CAR_FUEL"),
                "mileage" to allowed(AutoProbe.MILEAGE)
            ))
        }
    }

    companion object {
        fun allowed(context: Context, name: String) = context.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED
    }

    private fun allowed(name: String) = allowed(app, name)

    @SuppressLint("MissingPermission")
    private fun listen(window: ProbeWindow) {
        val manager = app.getSystemService(SensorManager::class.java)
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                if (running !== window) return
                val id = signals[event.sensor.type] ?: return
                if (event.values.isEmpty() || !event.values.all { it.isFinite() }) {
                    window.state(id, "unavailable")
                } else window.record(id, event.timestamp / 1_000_000L, SystemClock.elapsedRealtime())
            }
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        cleanup.add { manager?.unregisterListener(listener) }
        for ((type, id) in signals) {
            try {
                val sensor = manager?.getDefaultSensor(type)
                window.state(id, when {
                    sensor == null -> "unsupported"
                    manager.registerListener(listener, sensor, 50_000, main) -> "waiting"
                    else -> "unavailable"
                })
            } catch (_: SecurityException) {
                window.state(id, "denied")
            } catch (_: RuntimeException) {
                window.state(id, "unavailable")
            }
        }
        val id = "phone.location"
        val location = app.getSystemService(LocationManager::class.java)
        try {
            if (!allowed(Manifest.permission.ACCESS_FINE_LOCATION)) {
                window.state(id, "denied")
                return
            }
            if (location == null || LocationManager.GPS_PROVIDER !in location.allProviders) {
                window.state(id, "unsupported")
                return
            }
            val fixes = object : LocationListener {
                override fun onLocationChanged(fix: Location) {
                    if (running !== window) return
                    if (!allowed(Manifest.permission.ACCESS_FINE_LOCATION)) {
                        window.position.clear(true)
                        window.state(id, "denied")
                        return
                    }
                    window.capture(fix, phone = true)
                    window.record(id, fix.elapsedRealtimeNanos / 1_000_000L, SystemClock.elapsedRealtime())
                }
                override fun onProviderEnabled(provider: String) = Unit
                override fun onProviderDisabled(provider: String) {
                    if (running !== window) return
                    window.position.clear(true)
                    window.state(id, "unavailable")
                }
                @Deprecated("Legacy listener")
                override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
            }
            cleanup.add { location.removeUpdates(fixes) }
            window.state(id, if (location.isProviderEnabled(LocationManager.GPS_PROVIDER)) "waiting" else "unavailable")
            location.requestLocationUpdates(LocationManager.GPS_PROVIDER, 500L, 0f, fixes, Looper.getMainLooper())
        } catch (_: SecurityException) {
            window.state(id, "denied")
        } catch (_: RuntimeException) {
            window.state(id, "unavailable")
        }
    }

    fun stop() {
        val test = running ?: return
        running = null
        main.removeCallbacks(expiry)
        last = test.snapshot(SystemClock.elapsedRealtime())
        cleanup.forEach { runCatching { it() } }
        cleanup.clear()
    }

    fun close() {
        AutoProbe.disableDistance()
        stop()
        last = null
        channel.setMethodCallHandler(null)
    }
}

internal fun ProbeWindow.capture(fix: Location, phone: Boolean, stamp: Long? = null) {
    val now = SystemClock.elapsedRealtime()
    if (now !in start..end) return
    val time = fix.elapsedRealtimeNanos / 1_000_000L
    // An incompatible clock must not turn a delayed car position into a fresh one.
    val compatible = stamp == null || (stamp > 0 && stamp <= now &&
        now - stamp <= 2000L && kotlin.math.abs(stamp - time) <= 500L)
    val speed = if (fix.hasSpeed()) fix.speed.toDouble().takeIf { it in 0.0..100.0 } else null
    position.add(phone, PositionCheck.Fix(
        if (compatible) time else 0L, fix.latitude, fix.longitude,
        if (fix.hasAccuracy()) fix.accuracy.toDouble() else 0.0, speed
    ), now)
}
