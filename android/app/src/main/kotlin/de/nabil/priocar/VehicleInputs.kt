package de.nabil.priocar

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel

/** Source ownership follows the real projection session. A tablet in landscape
 * and a Bluetooth connection say nothing about access to a vehicle bus. */
internal class VehicleInputs(
    private val context: Context,
    private val channel: MethodChannel
) {
    companion object {
        private var projection: VehicleInputs? = null

        // Called on the main executor of an authenticated Car App Library session.
        fun autoSpeed(metresPerSecond: Double?, sampleAtMs: Long) {
            projection?.reading(metresPerSecond, sampleAtMs)
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var screen: Activity? = null
    private var port: VehiclePort? = null
    private var active = false
    private var closed = false
    private var projected = false
    private var generation = 0L
    private val supported = Build.VERSION.SDK_INT >= 29 &&
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_AUTOMOTIVE) &&
        runCatching { Class.forName("android.car.Car", false, context.classLoader) }.isSuccess
    private val state = VehicleReadings()
    private val deadline = Runnable { publish() }
    private var canName: String? = null
    private var canSample: PqSignals.Sample? = null
    private val bus = CanAccess(context) { name, sample ->
        canName = name
        canSample = sample
        publish()
    }
    private var previous: VehicleSnapshot? = null
    private var lastLampTime = -1L

    private fun snapshot(now: Long) = state.snapshot(
        now, if (projected) "Android Auto" else "Android Automotive", canName, canSample
    )

    fun status(): Map<String, Any?> {
        val now = SystemClock.elapsedRealtime()
        val current = snapshot(now)
        return mapOf(
            "projected" to projected,
            "automotive" to supported,
            "reverse" to current.reverse,
            "night" to state.night,
            "speedAge" to current.at?.let { now - it },
            "speedSource" to current.source,
            "can" to current.can,
            "lights" to current.lights
        )
    }

    fun ready() {
        active = true
        previous = null
        publish()
        refresh()
    }

    private fun publish() {
        if (closed || !active) return
        val now = SystemClock.elapsedRealtime()
        val live = snapshot(now)
        val old = previous
        previous = live
        if (old == null || old.source != live.source || old.at != live.at || old.mps != live.mps)
            channel.invokeMethod("vehicleSpeed", live.mps)
        if (old == null || old.reverse != live.reverse)
            channel.invokeMethod("vehicleReverse", live.reverse == true)
        if (old == null || old.night != live.night)
            channel.invokeMethod("vehicleNight", live.night)
        if (old == null || old.lights != live.lights ||
            (live.lights != null && live.lights != 0 && now - lastLampTime >= 900)) {
            channel.invokeMethod("vehicleLights", live.lights ?: 0)
            lastLampTime = now
        }
        main.removeCallbacks(deadline)
        state.age(now)?.let { main.postDelayed(deadline, VehicleReadings.MAX_AGE - it) }
    }

    private fun reading(value: Double?, timestamp: Long) {
        if (state.put(value, timestamp, SystemClock.elapsedRealtime())) publish()
    }

    fun foreground(activity: Activity, visible: Boolean) {
        if (closed || (!visible && screen !== activity)) return
        screen = if (visible) activity else null
        refresh()
    }

    fun project(on: Boolean) {
        if (closed || on == projected) return
        projected = on
        reset()
        if (on) projection = this else if (projection === this) projection = null
        refresh()
    }

    fun refresh() {
        if (closed) return
        val activity = screen
        val permitted = context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        bus.enable(active && permitted && (activity != null || projected || TripService.requested),
            activity != null && !activity.isFinishing && !activity.isDestroyed)
        if (projected || !supported) return
        if (activity == null || !permitted) {
            if (port != null) reset()
            return
        }
        val ticket = generation
        // Keep references to the optional platform library behind the feature
        // and API checks, including on phones with no android.car classes.
        try {
            val reader = port ?: AutomotivePort(context, object : VehiclePort.Events {
                override fun speed(mps: Double?, timestamp: Long) {
                    if (ticket == generation) reading(mps, timestamp)
                }
                override fun reverse(value: Boolean?) {
                    if (ticket != generation || value == state.reverse) return
                    state.reverse = value
                    publish()
                }
                override fun night(value: Boolean?) {
                    if (ticket != generation || value == state.night) return
                    state.night = value
                    publish()
                }
            }).also { port = it }
            reader.resume(activity)
        } catch (_: LinkageError) {
            reset()
        } catch (_: RuntimeException) {
            reset()
        }
    }

    private fun reset() {
        generation++
        port?.close()
        port = null
        main.removeCallbacks(deadline)
        state.clear()
        publish()
    }

    fun close() {
        closed = true
        if (projection === this) projection = null
        screen = null
        bus.close()
        reset()
    }
}

/** On-change properties keep their value until a change or service loss.
 * Speed is continuous and expires from its measurement time, not receipt time. */
internal class VehicleReadings {
    companion object { const val MAX_AGE = 2200L }

    var reverse: Boolean? = null
    var night: Boolean? = null
    private var measured: Long = -1
    private var value: Double? = null

    fun age(now: Long): Long? = (now - measured).takeIf { value != null && it in 0 until MAX_AGE }
    fun speed(now: Long): Double? = value?.takeIf { age(now) != null }

    fun put(mps: Double?, timestamp: Long, now: Long): Boolean {
        if (mps != null && (timestamp < measured || timestamp <= 0 ||
                timestamp > now || now - timestamp >= MAX_AGE)) return false
        if (mps == null || !mps.isFinite() || mps !in 0.0..(350.0 / 3.6)) {
            value = null
        } else {
            measured = timestamp
            value = mps
        }
        return true
    }

    fun snapshot(now: Long, platform: String, can: String?, sample: PqSignals.Sample?): VehicleSnapshot {
        val pq = sample?.takeIf { can != null && it.current(now) }
        val body = pq?.takeIf { it.bodyCurrent(now) }
        val primary = speed(now)
        val source = if (primary != null) platform else can?.takeIf { pq != null }
        val lowBeams = body?.lamps?.let { it and 8 != 0 }
        return VehicleSnapshot(
            primary ?: pq?.mps, if (primary != null) measured else pq?.time, source,
            reverse ?: body?.reverse, night ?: lowBeams, body?.lamps, can?.takeIf { pq != null }
        )
    }

    fun clear() {
        value = null
        measured = -1
        reverse = null
        night = null
    }
}

internal data class VehicleSnapshot(
    val mps: Double?, val at: Long?, val source: String?, val reverse: Boolean?,
    val night: Boolean?, val lights: Int?, val can: String?
)

internal interface VehiclePort {
    interface Events {
        fun speed(mps: Double?, timestamp: Long)
        fun reverse(value: Boolean?)
        fun night(value: Boolean?)
    }
    fun resume(activity: Activity)
    fun close()
}
