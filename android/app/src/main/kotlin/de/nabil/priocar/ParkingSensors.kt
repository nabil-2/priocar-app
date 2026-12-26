package de.nabil.priocar

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.*

/** Only the last reading and integrated yaw are retained. The independent
 * timeout still runs when the Dart client is suspended or disconnected. */
internal class ParkingSensors(app: Context, messenger: BinaryMessenger, private val foreground: () -> Boolean) {
    private val manager = app.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val channel = MethodChannel(messenger, "priocar/parking_sensors")
    private val main = Handler(Looper.getMainLooper())
    private var active: Window? = null
    private val expiry = Runnable { stop() }

    private inner class Window(val start: Long) : SensorEventListener {
        private var pressure: Double? = null
        private var gravity: DoubleArray? = null
        private var yaw = 0.0
        private var pTime = 0L
        private var gTime = 0L
        private var yTime = 0L

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

        override fun onSensorChanged(event: SensorEvent) {
            if (active !== this) return
            val t = event.timestamp / 1_000_000L
            val now = SystemClock.elapsedRealtime()
            if (now - start > 180000L || !foreground()) { stop(); return }
            if (t < start || now - t !in 0L..1000L || event.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) return
            val values = event.values
            when (event.sensor.type) {
                Sensor.TYPE_PRESSURE -> {
                    val p = values.firstOrNull()?.toDouble() ?: return
                    if (p !in 700.0..1100.0 || t <= pTime) return
                    pressure = p
                    pTime = t
                }
                Sensor.TYPE_GRAVITY -> {
                    if (values.size < 3 || t <= gTime) return
                    val g = DoubleArray(3) { values[it].toDouble() }
                    val length = sqrt(g.sumOf { it * it })
                    if (length !in 9.0..10.6 || g[2] < 6.0) return
                    gravity = DoubleArray(3) { g[it] / length }
                    gTime = t
                }
                Sensor.TYPE_GYROSCOPE -> {
                    val g = gravity ?: return
                    if (values.size < 3 || t <= yTime || abs(t - gTime) > 500L) return
                    val rate = (0..2).sumOf { values[it] * g[it] }
                    if (rate !in -3.0..3.0) return
                    if (t - yTime in 1L..500L) yaw += Math.toDegrees(abs(rate) * (t - yTime) / 1000)
                    yTime = t
                }
            }
        }

        fun read(now: Long): Map<String, Any?> = mapOf(
            "ms" to now - start,
            "pressure" to pressure?.takeIf { now - pTime <= 1500L },
            "pitch" to gravity?.takeIf { now - gTime <= 1000L }?.let { Math.toDegrees(asin(it[1])) },
            "yaw" to yaw.takeIf { yTime > 0L && now - yTime <= 1000L }
        )
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    stop()
                    val window = Window(SystemClock.elapsedRealtime())
                    active = window
                    val ready = runCatching {
                        foreground() && manager != null && listOf(
                            Sensor.TYPE_PRESSURE, Sensor.TYPE_GRAVITY, Sensor.TYPE_GYROSCOPE
                        ).all { type ->
                            val sensor = manager.getDefaultSensor(type) ?: return@all false
                            manager.registerListener(window, sensor, SensorManager.SENSOR_DELAY_UI, main)
                        }
                    }.getOrDefault(false)
                    if (ready) main.postDelayed(expiry, 180000L) else stop()
                    result.success(ready)
                }
                "read" -> {
                    if (!foreground()) stop()
                    result.success(active?.read(SystemClock.elapsedRealtime()))
                }
                "stop" -> { stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    fun stop() {
        main.removeCallbacks(expiry)
        val old = active ?: return
        active = null
        runCatching { manager?.unregisterListener(old) }
    }

    fun close() {
        stop()
        channel.setMethodCallHandler(null)
    }
}
