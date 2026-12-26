package de.nabil.priocar

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs

/** Short foreground-only samples. No sensor events or locations are stored.
 * Android device axes stay fixed across display rotations. */
internal class MotionSamples(context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler, SensorEventListener {
    private val channel = EventChannel(messenger, "priocar/motion_samples")
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val rotation = sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
        ?: sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
    private val angular = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val acceleration = sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private val matrix = FloatArray(9)
    private val spin = FloatArray(3)
    private var orientationAt = 0L
    private var spinAt = 0L
    private var emittedAt = 0L
    private var sink: EventChannel.EventSink? = null

    init { channel.setStreamHandler(this) }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val ok = listOf(rotation, angular, acceleration).all { sensor ->
            sensor != null && sensors.registerListener(this, sensor, 40_000)
        }
        if (!ok) {
            stop()
            events.endOfStream()
        } else sink = events
    }

    override fun onSensorChanged(event: SensorEvent) {
        val output = sink ?: return
        val time = event.timestamp
        val values = event.values
        if (values.size < 3 || time <= 0 ||
            event.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) return
        when (event.sensor) {
            rotation -> {
                SensorManager.getRotationMatrixFromVector(matrix, values)
                orientationAt = time
            }
            angular -> {
                values.copyInto(spin, 0, 0, 3)
                spinAt = time
            }
            acceleration -> {
                val lag = SystemClock.elapsedRealtimeNanos() - time
                if (time - emittedAt < 30_000_000L ||
                    abs(time - orientationAt) > 85_000_000L ||
                    abs(time - spinAt) > 85_000_000L || lag !in 0L..150_000_000L) return
                emittedAt = time
                val raw = event.sensor.type == Sensor.TYPE_ACCELEROMETER
                val row = DoubleArray(11)
                row[0] = time / 1e9
                row[1] = if (raw) 1.0 else 0.0
                for (i in 0..2) {
                    row[2 + i] = values[i].toDouble()
                    row[5 + i] = matrix[6 + i].toDouble()
                    row[8 + i] = spin[i].toDouble()
                }
                output.success(row)
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    override fun onCancel(arguments: Any?) = stop()
    private fun stop() {
        sensors.unregisterListener(this)
        sink = null
        orientationAt = 0L
        spinAt = 0L
        emittedAt = 0L
    }
    fun close() {
        stop()
        channel.setStreamHandler(null)
    }
}
