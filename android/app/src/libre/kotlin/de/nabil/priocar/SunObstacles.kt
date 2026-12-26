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
import io.flutter.plugin.common.StandardMethodCodec
import org.json.JSONObject
import kotlin.math.*

/** Preview-only. Reuse an immutable snapshot of the local DEM and the
 * packaged roof anchors. Never request tiles or retain route positions. */
internal class SunObstacles(context: Context, messenger: BinaryMessenger) {
    private val assets = context.assets
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var closed = false
    private var finish: Runnable? = null
    private val channel = MethodChannel(messenger, "priocar/sun_obstacles",
        StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
    private data class Roof(val lat: Double, val lon: Double, val height: Double)
    private fun key(y: Int, x: Int) = (y.toLong() shl 32) xor x.toLong()
    private fun cell(value: Double) = floor(value * 400).toInt()
    private val roofs by lazy {
        val table = HashMap<Long, MutableList<Roof>>()
        runCatching {
            val stream = runCatching { assets.open("landmarks/region/clearance.json") }
                .getOrElse { assets.open("landmarks/clearance.json") }
            val features = stream.bufferedReader().use { JSONObject(it.readText()) }.getJSONArray("features")
            for (i in 0 until features.length()) {
                val feature = features.getJSONObject(i)
                val height = feature.getJSONObject("properties").getDouble("render_height")
                val geometry = feature.getJSONObject("geometry")
                if (geometry.getString("type") != "MultiPoint" || height !in 5.0..400.0) continue
                val points = geometry.getJSONArray("coordinates")
                for (j in 0 until points.length()) {
                    val point = points.getJSONArray(j)
                    val lat = point.getDouble(1)
                    val lon = point.getDouble(0)
                    table.getOrPut(key(cell(lat), cell(lon))) { mutableListOf() }
                        .add(Roof(lat, lon, height))
                }
            }
        }.onFailure { table.clear() }
        table
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "light") {
                main.post { light(result) }
                return@setMethodCallHandler
            }
            val rows = call.arguments as? DoubleArray
            if (call.method != "horizon" || rows == null || rows.size % 4 != 0 ||
                rows.size > 6000 || rows.any { !it.isFinite() }) {
                result.notImplemented()
            } else {
                runCatching { sample(rows) }
                    .onSuccess { result.success(it) }
                    .onFailure { result.error("unavailable", null, null) }
            }
        }
    }

    fun close() {
        closed = true
        finish?.run()
        channel.setMethodCallHandler(null)
    }

    // Only during an explicit preview at the current location. A solitary
    // reading (common on change-only sensors) is deliberately inconclusive.
    private fun light(result: MethodChannel.Result) {
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_LIGHT)
        if (closed || sensor == null || finish != null) {
            result.success(null)
            return
        }
        val values = mutableListOf<Double>()
        val start = SystemClock.elapsedRealtimeNanos()
        val listener = object : SensorEventListener {
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
            override fun onSensorChanged(event: SensorEvent) {
                val value = event.values.firstOrNull()?.toDouble() ?: return
                if (event.timestamp < start || value !in 0.0..200000.0 ||
                    event.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) return
                if (values.size < 16) values.add(value)
            }
        }
        val done = Runnable {
            finish?.let { main.removeCallbacks(it) }
            finish = null
            sensors.unregisterListener(listener)
            result.success(if (closed || values.size < 3) null else values.sorted()[values.size / 2])
        }
        finish = done
        if (sensors.registerListener(listener, sensor, 100000)) main.postDelayed(done, 850)
        else done.run()
    }

    private fun sample(rows: DoubleArray): DoubleArray {
        val elevation = TerrainGrid.sampler()
        val out = DoubleArray(rows.size / 4 * 3) { Double.NaN }
        for (i in rows.indices step 4) {
            val lat = rows[i]
            val lon = rows[i + 1]
            if (lat !in -80.0..80.0 || lon !in -180.0..180.0) continue
            val az = Math.toRadians(rows[i + 2])
            val bearing = Math.toRadians(rows[i + 3])
            val east = 111320 * cos(Math.toRadians(lat))
            val idx = i / 4 * 3
            val ground = elevation(lat, lon)
            fun height(angle: Double, distance: Double) =
                elevation(lat + cos(angle) * distance / 111320, lon + sin(angle) * distance / east)
            if (ground != null) {
                val ahead = height(bearing, 30.0)
                val behind = height(bearing, -30.0)
                if (ahead != null && behind != null) {
                    out[idx] = Math.toDegrees(atan2(ahead - behind, 60.0))
                }
                var horizon = Double.NEGATIVE_INFINITY
                for (m in 30..900 step 30) {
                    val z = height(az, m.toDouble()) ?: continue
                    horizon = max(horizon, Math.toDegrees(atan2(z - ground - 1.2, m.toDouble())))
                }
                if (horizon.isFinite()) out[idx + 1] = horizon
            }
            if (lat !in 53.35..53.8 || lon !in 9.6..10.4) continue
            var roof = Double.NEGATIVE_INFINITY
            for (y in cell(lat) - 2..cell(lat) + 2) {
                for (x in cell(lon) - 3..cell(lon) + 3) {
                    for (anchor in roofs[key(y, x)] ?: continue) {
                        val dx = (anchor.lon - lon) * east
                        val dy = (anchor.lat - lat) * 111320
                        val distance = dx * sin(az) + dy * cos(az)
                        if (distance !in 10.0..420.0 ||
                            abs(dx * cos(az) - dy * sin(az)) > 8.0) continue
                        // Anchors are rounded up and sparse. Mark as possible
                        // occlusion only, even when the terrain is available.
                        val dz = ground?.let { base ->
                            elevation(anchor.lat, anchor.lon)?.minus(base)
                        } ?: 0.0
                        roof = max(roof, Math.toDegrees(atan2(anchor.height + dz - 1.2, distance)))
                    }
                }
            }
            if (roof.isFinite()) out[idx + 2] = roof
        }
        return out
    }
}
