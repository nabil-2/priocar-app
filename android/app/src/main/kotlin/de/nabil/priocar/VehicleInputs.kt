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
        fun autoElectric(value: Boolean?) {
            projection?.let {
                it.state.electric = value
                it.publish()
            }
        }

        fun autoRange(metres: Double?, sampleAtMs: Long) {
            projection?.rangeReading(metres, sampleAtMs)
        }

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
    private var linked: Boolean? = null
    private var canLinked = false
    private var automotiveLinked = false
    private val bus = CanAccess(context, { connected ->
        canLinked = connected == true
        linked = if (automotiveLinked) true else connected
        publish()
    }) { name, sample ->
        canName = name
        canSample = sample
        publish()
    }
    private var previous: VehicleSnapshot? = null
    private var lastLampTime = -1L

    private fun snapshot(now: Long) = state.snapshot(
        now, if (projected) "Android Auto" else "Android Automotive", canName, canSample,
        linked
    )

    fun status(): Map<String, Any?> {
        val now = SystemClock.elapsedRealtime()
        val current = snapshot(now)
        return mapOf(
            "projected" to projected,
            "automotive" to supported,
            "reverse" to current.reverse,
            "night" to current.night,
            "speedAge" to current.at?.let { now - it },
            "speedSource" to current.source,
            "can" to current.can,
            "lights" to current.lights,
            "linked" to current.linked,
            "indicators" to current.indicators,
            "indicatorsAge" to current.bodyAt?.let { now - it },
            "doors" to current.doors,
            "doorsAge" to current.bodyAt?.let { now - it },
            "yaw" to current.yaw,
            "yawAge" to current.yawAt?.let { now - it },
            "range" to current.range,
            "electric" to current.electric,
            "rangeAge" to current.rangeAt?.let { now - it },
            "rangeSource" to current.range?.let { if (projected) "Android Auto" else "Android Automotive" }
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
        if (old == null || old.source != live.source || old.at != live.at || old.mps != live.mps) {
            // Different speed sources may use different offsets. Don't
            // interpret a handoff between the host and CAN as braking.
            val handoff = old?.mps != null && live.mps != null && old.source != live.source
            channel.invokeMethod(if (handoff) "vehicleSpeedHandoff" else "vehicleSpeed", live.mps)
        }
        if (old == null || old.reverse != live.reverse)
            channel.invokeMethod("vehicleReverse", live.reverse == true)
        if (old == null || old.night != live.night)
            channel.invokeMethod("vehicleNight", live.night)
        if (old == null || old.linked != live.linked)
            channel.invokeMethod("vehicleLinked", live.linked)
        if (old == null || old.doors != live.doors || old.bodyAt != live.bodyAt)
            channel.invokeMethod("vehicleDoors", live.doors)
        if (old == null || old.indicators != live.indicators || old.bodyAt != live.bodyAt)
            channel.invokeMethod("vehicleIndicators", live.indicators)
        if (old == null || old.yawAt != live.yawAt || old.yaw != live.yaw)
            channel.invokeMethod("vehicleYaw", live.yaw)
        if (old == null || old.electric != live.electric)
            channel.invokeMethod("vehicleElectric", live.electric)
        if (old == null || old.rangeAt != live.rangeAt || old.range != live.range)
            channel.invokeMethod("vehicleRange", live.range)
        if (old == null || old.lights != live.lights ||
            (live.lights != null && now - lastLampTime >= 900)) {
            channel.invokeMethod("vehicleLampState", live.lights)
            lastLampTime = now
        }
        main.removeCallbacks(deadline)
        val speedDue = state.age(now)?.let { VehicleReadings.MAX_AGE - it }
        val rangeDue = live.rangeAt?.let { VehicleReadings.RANGE_AGE - (now - it) }
        val due = if (speedDue == null) rangeDue else minOf(speedDue, rangeDue ?: speedDue)
        if (due != null) main.postDelayed(deadline, due)
    }

    private fun rangeReading(value: Double?, timestamp: Long) {
        if (state.putRange(value, timestamp, SystemClock.elapsedRealtime())) publish()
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
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || projected || !supported) return
        if (activity == null || !permitted) {
            if (port != null) reset()
            return
        }
        val ticket = generation
        // Keep references to the optional platform library behind the feature
        // and API checks, including on phones with no android.car classes.
        try {
            val reader = port ?: AutomotivePort(context, object : VehiclePort.Events {
                override fun connected(value: Boolean) {
                    if (ticket != generation || automotiveLinked == value) return
                    automotiveLinked = value
                    linked = canLinked || automotiveLinked
                    publish()
                }
                override fun range(metres: Double?, timestamp: Long) {
                    if (ticket == generation) rangeReading(metres, timestamp)
                }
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
        if (automotiveLinked && !canLinked) linked = null
        automotiveLinked = false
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
    companion object {
        const val MAX_AGE = 2200L
        const val RANGE_AGE = 60000L
    }

    var reverse: Boolean? = null
    var night: Boolean? = null
    private var measured: Long = -1
    private var value: Double? = null

    fun age(now: Long): Long? = (now - measured).takeIf { value != null && it in 0 until MAX_AGE }
    fun speed(now: Long): Double? = value?.takeIf { age(now) != null }

    fun put(mps: Double?, timestamp: Long, now: Long): Boolean {
        // Preserve the timestamp of a fault just as we do for range. A late
        // old fault must not hide a newer speed, and a delayed measurement
        // must not bring a faulted or disconnected source back to life.
        if (timestamp > now || timestamp > 0 && timestamp < measured) return false
        if (mps == null || mps !in 0.0..(350.0 / 3.6)) {
            value = null
            if (timestamp > 0) measured = timestamp
        } else {
            if (timestamp <= 0 || timestamp <= measured || now - timestamp >= MAX_AGE) return false
            measured = timestamp
            value = mps
        }
        return true
    }

    var electric: Boolean? = null
    private var range: Double? = null
    private var rangeAt = -1L
    fun putRange(metres: Double?, timestamp: Long, now: Long): Boolean {
        if (timestamp > now || timestamp > 0 && timestamp < rangeAt) return false
        if (metres == null || metres !in 0.0..3000000.0) {
            range = null
            if (timestamp in 1..now) rangeAt = timestamp
        } else {
            // A previously invalidated sample cannot become fresh again
            // because the host sent it a second time.
            if (timestamp <= 0L || timestamp <= rangeAt || now - timestamp !in 0 until RANGE_AGE) return false
            rangeAt = timestamp
            range = metres
        }
        return true
    }

    fun snapshot(now: Long, platform: String, can: String?, sample: PqSignals.Sample?,
                 linked: Boolean? = null): VehicleSnapshot {
        val pq = sample?.takeIf { can != null && it.current(now) }
        val body = pq?.takeIf { it.bodyCurrent(now) }
        val motion = pq?.takeIf { it.yawCurrent(now) }
        val remaining = range?.takeIf { now - rangeAt in 0 until RANGE_AGE }
        val primary = speed(now)
        val source = if (primary != null) platform else can?.takeIf { pq != null }
        val lowBeams = body?.lamps?.let { it and 8 != 0 }
        return VehicleSnapshot(
            primary ?: pq?.mps, if (primary != null) measured else pq?.time, source,
            reverse ?: body?.reverse, night ?: lowBeams, body?.lamps, can?.takeIf { pq != null },
            body?.indicators, body?.doors, body?.bodyTime, motion?.yaw, motion?.yawTime,
            remaining, rangeAt.takeIf { remaining != null }, linked, electric.takeIf { remaining != null }
        )
    }

    fun clear() {
        value = null
        measured = -1
        rangeAt = -1
        range = null
        electric = null
        reverse = null
        night = null
    }
}

internal data class VehicleSnapshot(
    val mps: Double?, val at: Long?, val source: String?, val reverse: Boolean?,
    val night: Boolean?, val lights: Int?, val can: String?,
    val indicators: Int?, val doors: Int?, val bodyAt: Long?,
    val yaw: Double?, val yawAt: Long?, val range: Double?, val rangeAt: Long?, val linked: Boolean?,
    val electric: Boolean?
)

internal interface VehiclePort {
    interface Events {
        fun connected(value: Boolean)
        fun range(metres: Double?, timestamp: Long)
        fun speed(mps: Double?, timestamp: Long)
        fun reverse(value: Boolean?)
        fun night(value: Boolean?)
    }
    fun resume(activity: Activity)
    fun close()
}
