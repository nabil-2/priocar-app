package de.nabil.priocar

import android.app.ActivityManager
import android.content.Context
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** One process-wide policy. Capture paired MapLibre callbacks on each
 * actual surface. Idle time between frames is deliberately excluded. */
internal class ThermalProbe(private val app: Context, messenger: BinaryMessenger) {
    companion object {
        @Volatile private var pressure = 0
        @Volatile private var appliedAt = -60000L
        val level: Int
            get() = if (SystemClock.elapsedRealtime() - appliedAt in 0L..30000L) pressure else 0
        @Volatile private var phoneMask = 7
        @Volatile private var carMask = 7
        private val handset = Window()
        private val projection = Window()
        const val GLOW = 1
        const val ROOFS = 2
        const val FLAGS = 4
        fun full(phone: Boolean, group: Int) = level == 0 || ((if (phone) phoneMask else carMask) and group) != 0
        fun frame(phone: Boolean, duration: Long, zoom: Double, night: Boolean, satellite: Boolean) {
            if (duration <= 0L) return
            (if (phone) handset else projection).record(duration, zoom, night, satellite)
        }
    }

    private class Window {
        private val times = DoubleArray(256)
        private var count = 0
        private var peak = 0.0
        private var zoom = 0.0
        private var night = false
        private var satellite = false
        @Synchronized fun record(nanos: Long, scale: Double, dark: Boolean, aerial: Boolean) {
            val ms = nanos / 1e6
            peak = maxOf(peak, ms)
            times[count++ % times.size] = ms
            zoom = scale
            night = dark
            satellite = aerial
        }
        @Synchronized fun drain(): Map<String, Any> {
            val data = mapOf("times" to times.copyOf(minOf(count, times.size)),
                "peak" to peak, "zoom" to zoom, "night" to night, "satellite" to satellite)
            count = 0
            peak = 0.0
            return data
        }
    }

    private val channel = MethodChannel(messenger, "priocar/thermal", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue())
    private var lastReserve: Long? = null
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (closed) result.notImplemented()
            else when (call.method) {
                "read" -> result.success(read())
                "apply" -> {
                    val args = call.arguments as? Map<*, *>
                    apply(args)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
    @Synchronized private fun apply(args: Map<*, *>?) {
        if (closed) return
        appliedAt = SystemClock.elapsedRealtime()
        pressure = (args?.get("level") as? Int)?.coerceIn(0, 2) ?: 0
        phoneMask = (args?.get("phone") as? Int)?.coerceIn(0, 7) ?: 7
        carMask = (args?.get("car") as? Int)?.coerceIn(0, 7) ?: 7
    }
    private fun read(): Map<String, Any?> {
        val power = app.getSystemService(PowerManager::class.java)
        val now = SystemClock.elapsedRealtime()
        val status = if (Build.VERSION.SDK_INT >= 29) runCatching { power.currentThermalStatus }.getOrNull() else null
        val used = if (Build.VERSION.SDK_INT >= 30 && now - (lastReserve ?: -10000L) >= 10000L) {
            lastReserve = now
            runCatching { power.getThermalHeadroom(0).toDouble() }.getOrNull()?.takeIf { it.isFinite() && it > 0 }
        } else null
        val memory = runCatching {
            ActivityManager.MemoryInfo().also { app.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
        }.getOrNull()
        val battery = app.getSystemService(BatteryManager::class.java)
        val charging = runCatching { battery.isCharging }.getOrNull()
        val current = runCatching { battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW) }
            .getOrNull()?.takeIf { it != Int.MIN_VALUE && it != 0 }
        return mapOf("phone" to handset.drain(), "car" to projection.drain(),
            "status" to status, "used" to used, "available" to memory?.availMem,
            "low" to memory?.lowMemory, "charging" to charging, "microamps" to current)
    }

    @Synchronized fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        pressure = 0
        phoneMask = 7
        carMask = 7
        handset.drain()
        projection.drain()
    }
}
