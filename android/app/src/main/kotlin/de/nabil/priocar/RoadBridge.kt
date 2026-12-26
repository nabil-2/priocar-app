package de.nabil.priocar

import android.content.Context
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.widget.FrameLayout
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

data class RoadPoint(val lat: Double, val lon: Double)
// Horizontal alignment is always centred, independent of heading and tilt.
enum class RoadAnchor(val y: Float, val alignment: String) {
    CENTER(.5f, "center"), BOTTOM(1f, "bottom")
}

internal fun String.isStopIcon() = length == 4 && startsWith("via") && this[3] in '1'..'9'

data class RoadPin(val id: String, val point: RoadPoint, val icon: String, val level: Int, val rotation: Double) {
    internal val savedPlace get() = icon == "home" || icon == "work"
    internal val routePlace get() = icon == "goal" || icon.isStopIcon()
    internal val isCamera get() = when (icon) {
        "camera", "mobile", "active", "activeMobile" -> true
        else -> false
    }
    val anchor: RoadAnchor get() = if (savedPlace || routePlace || isCamera) RoadAnchor.BOTTOM else RoadAnchor.CENTER
}
data class RoadCamera @JvmOverloads constructor(
    val target: RoadPoint, val zoom: Double, val bearing: Double, val tilt: Double,
    val ahead: Boolean, val animate: Boolean, val tourFlight: Int? = null
)
data class RoadFrame @JvmOverloads constructor(
    val camera: RoadCamera?, val pins: List<RoadPin>, val route: List<RoadPoint>,
    val avatar: String = "arrow", val focus: Boolean = false,
    val focusTop: Float = 0f, val focusBottom: Float = 0f,
    val speedMps: Double = 0.0, val approachingStop: Boolean = false,
    val slowOrbit: Boolean = false, val vehicleLights: Int = 0,
    val vehiclePaint: Int = 0, val vehicleDoors: Int = 0,
    val performanceMode: Boolean = true,
    val alternatives: List<List<RoadPoint>> = emptyList(),
    val buildings3d: Boolean = true,
    val satellite: Boolean = false,
    val terrain: Boolean = false,
    val traffic: Boolean = false,
    val tomTom: Boolean = false,
    val routeTraffic: RouteTraffic? = null,
    val routeSource: String? = null,
    val cameraDots: String? = null,
    val streetAccuracy: Double = 0.0, val streetCourse: Double? = null,
    val access: List<List<RoadPoint>> = emptyList(),
    val focusLeft: Float = 0f, val focusRight: Float = 0f,
    val guidance: Boolean = false
)

interface RoadEvents {
    fun gesture()
    fun tourArrived(flight: Int) {}
    fun bearing(degrees: Double) {}
    fun trafficState(status: String, area: String?, observations: Int, at: Long) {}
    val watchBounds: Boolean get() = false
    val picking: Boolean get() = false
    fun hideBounds() {}
    fun bounds(south: Double, west: Double, north: Double, east: Double, zoom: Double) {}
    fun zoom(delta: Double) {}
    fun tilt(degrees: Double) {}
    fun alternative(index: Int) {}
    fun choose(lat: Double, lon: Double)
    fun failure()
    fun loaded()
}

interface RoadSurface {
    val view: View
    fun start()
    fun resume()
    fun pause()
    fun stop()
    fun destroy()
    fun render(frame: RoadFrame)
    fun orient(north: Boolean, tilt: Double?): Boolean = false
    fun lowMemory() {}
}

/**
 * A platform view can receive down, move and up events late in a batch.
 * Use input timestamps and travel distance, so a delayed swipe cannot drop
 * a destination pin. Outside the close-up, the SDK owns pan and pinch.
 */
class RoadTouch(context: Context, private val select: (Float, Float) -> Unit) : FrameLayout(context) {
    private val slop = ViewConfiguration.get(context).scaledTouchSlop.toFloat()
    internal var gestures: RoadGestures? = null
    internal var interruptMotion: (() -> Unit)? = null
    internal var releaseMotion: (() -> Unit)? = null
    internal var readTiltPose: (() -> MapAim?)? = null
    internal var previewTilt: ((MapAim) -> Unit)? = null
    internal var commitTilt: ((Double) -> Unit)? = null
    private val tilt = RoadTilt(this, slop)
    internal var touching = false
        private set
    private var start: Long? = null
    internal var closeFocus: (() -> Boolean)? = null
    internal var dismissFocus: (() -> Unit)? = null
    internal var dragFocus: ((dx: Float, dy: Float) -> Unit)? = null
    private var consumed = false
    private var focusPointer = -1
    private var dragging = false
    private var x = 0f
    private var y = 0f

    private fun moveFocus(px: Float, py: Float) {
        if (focusPointer < 0) return
        val dx = px - x
        val dy = py - y
        if (!dx.isFinite() || !dy.isFinite()) {
            focusPointer = -1
            return
        }
        if (!dragging && dx * dx + dy * dy <= slop * slop) return
        dragging = true
        x = px
        y = py
        if (dx != 0f || dy != 0f) dragFocus?.invoke(dx, dy)
    }

    private fun focusTouch(event: MotionEvent) {
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_DOWN) {
            focusPointer = event.getPointerId(0)
            dragging = false
            x = event.x
            y = event.y
            return
        }
        // Once a second finger appears, swallow the rest of the gesture.
        // Never reinterpret a different pointer's position as an orbit delta.
        if (event.pointerCount != 1 || action == MotionEvent.ACTION_POINTER_DOWN ||
            action == MotionEvent.ACTION_POINTER_UP || event.getPointerId(0) != focusPointer ||
            closeFocus?.invoke() != true) focusPointer = -1
        if (focusPointer >= 0 && (action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_UP)) {
            for (i in 0 until event.historySize) {
                moveFocus(event.getHistoricalX(i), event.getHistoricalY(i))
            }
            moveFocus(event.x, event.y)
        }
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            val tap = action == MotionEvent.ACTION_UP && focusPointer >= 0 && !dragging &&
                event.eventTime - event.downTime < ViewConfiguration.getLongPressTimeout()
            consumed = false
            focusPointer = -1
            if (tap) dismissFocus?.invoke()
        }
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            start = null
            consumed = closeFocus?.invoke() == true
        }
        // The entire stream belongs to the close-up even if it ends while
        // the finger is down. Neither gestures nor pins can reach the map.
        if (consumed) {
            focusTouch(event)
            return true
        }
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            touching = true
            interruptMotion?.invoke()
        }
        val lifted = event.actionMasked == MotionEvent.ACTION_UP ||
            event.actionMasked == MotionEvent.ACTION_CANCEL
        if (lifted) touching = false
        if (tilt.consume(event) {
            val cancel = MotionEvent.obtain(event)
            cancel.action = MotionEvent.ACTION_CANCEL
            try { super.dispatchTouchEvent(cancel) } finally { cancel.recycle() }
        }) {
            if (lifted) releaseMotion?.invoke()
            return true
        }
        gestures?.touch(event)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                start = event.eventTime
                x = event.x
                y = event.y
            }
            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> start = null
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                // Android can batch an entire movement away from the press
                // point and back into one packet. Check every sample before
                // treating a stationary release as a destination request.
                if (start != null) {
                    for (i in 0..event.historySize) {
                        val dx = (if (i == event.historySize) event.x else event.getHistoricalX(i)) - x
                        val dy = (if (i == event.historySize) event.y else event.getHistoricalY(i)) - y
                        if (!dx.isFinite() || !dy.isFinite() || dx * dx + dy * dy > slop * slop) {
                            start = null
                            break
                        }
                    }
                }
                if (event.actionMasked == MotionEvent.ACTION_UP) {
                    val began = start
                    start = null
                    if (began != null && event.eventTime - began >= ViewConfiguration.getLongPressTimeout()) {
                        select(x, y)
                    }
                }
            }
        }
        val handled = super.dispatchTouchEvent(event)
        if (!handled || lifted) {
            touching = false
            releaseMotion?.invoke()
        }
        return handled
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_SCROLL) {
            interruptMotion?.invoke()
            gestures?.scroll()
        }
        return super.dispatchGenericMotionEvent(event)
    }
}

class RoadFactory(private val owner: LifecycleOwner, private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        RoadBridge(context, owner, MethodChannel(messenger, "priocar/road/$viewId"),
            (args as? Map<*, *>)?.get("night") == true,
            (args as? Map<*, *>)?.get("watchBounds") == true,
            (args as? Map<*, *>)?.get("picking") == true)
}

/** Match the activity lifecycle even if Flutter removes a map while resumed. */
private class RoadBridge(
    context: Context, private val owner: LifecycleOwner, private val channel: MethodChannel, night: Boolean,
    override val watchBounds: Boolean,
    override val picking: Boolean
) : PlatformView, DefaultLifecycleObserver, RoadEvents {
    private var started = false
    private var resumed = false
    private var disposed = false
    private var listening = false
    private var state: String? = null
    private val map = NativeRoad(context, this, night)
    private val frames = RoadFrames()

    init {
        owner.lifecycle.addObserver(this)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "appearance" && !disposed) {
                map.appearance(call.arguments == true)
                result.success(null)
            } else if (call.method == "pickCentre" && !disposed) {
                result.success(map.pickCentre()?.let { listOf(it.lat, it.lon) })
            } else if (call.method == "orient" && !disposed) {
                val tilt = call.argument<Number>("tilt")?.toDouble()?.takeIf { it in 0.0..60.0 }
                result.success(map.orient(call.argument<Boolean>("north") == true, tilt))
            } else if (call.method != "render" || disposed) {
                result.notImplemented()
            } else {
                if (!listening) {
                    listening = true
                    state?.let { send(it) }
                }
                map.render(frames.decode(call.arguments as Map<*, *>))
                result.success(null)
            }
        }
    }

    private fun send(name: String, argument: Any? = null) {
        if (!disposed && listening) channel.invokeMethod(name, argument)
    }

    private var lastBearing = Double.NaN
    override fun bearing(degrees: Double) {
        if (!degrees.isFinite() || disposed || !listening) return
        if (lastBearing.isFinite() && kotlin.math.abs(wrapDegrees(degrees - lastBearing)) < 1 &&
            (degrees != 0.0 || lastBearing == 0.0)) return
        lastBearing = degrees
        send("bearing", degrees)
    }
    override fun hideBounds() = send("bounds", null)
    override fun trafficState(status: String, area: String?, observations: Int, at: Long) =
        send("trafficState", listOf(status, area, observations, at))
    override fun bounds(south: Double, west: Double, north: Double, east: Double, zoom: Double) =
        send("bounds", listOf(south, west, north, east, zoom))
    override fun gesture() = send("gesture")
    override fun tourArrived(flight: Int) = send("tourArrived", flight)
    override fun zoom(delta: Double) = send("zoom", delta)
    override fun tilt(degrees: Double) = send("tilt", degrees)
    override fun alternative(index: Int) = send("alternative", index)
    override fun choose(lat: Double, lon: Double) = send("choose", listOf(lat, lon))
    override fun failure() { state = "failed"; send("failed") }
    override fun loaded() { state = "loaded"; send("loaded") }
    override fun getView() = map.view

    override fun onStart(owner: LifecycleOwner) {
        if (!started && !disposed) { map.start(); started = true }
    }
    override fun onResume(owner: LifecycleOwner) {
        if (!resumed && !disposed) { map.resume(); resumed = true }
    }
    override fun onPause(owner: LifecycleOwner) {
        if (resumed) { map.pause(); resumed = false }
    }
    override fun onStop(owner: LifecycleOwner) {
        if (started) { map.stop(); started = false }
    }
    override fun onDestroy(owner: LifecycleOwner) = dispose()
    override fun dispose() {
        if (disposed) return
        disposed = true
        owner.lifecycle.removeObserver(this)
        channel.setMethodCallHandler(null)
        onPause(owner)
        onStop(owner)
        map.destroy()
    }
}

/** Consume the delta format from RoadScene for either independent display. */
internal class RoadFrames {
    // The local viewport arrives on its own schedule. Keep the vehicle,
    // instructions, stops and highlighted warning in the live driving stream.
    private fun mergeCameraPins(driving: List<RoadPin>, sites: List<RoadPin>, overview: Boolean): List<RoadPin> {
        if (sites.isEmpty() && !overview) return driving
        val markers = ArrayList<RoadPin>(driving.size + sites.size)
        val byPosition = LinkedHashMap<RoadPoint, RoadPin>()
        for (site in sites) {
            if (site.icon == "camera" || site.icon == "mobile") byPosition[site.point] = site
        }
        for (pin in driving) {
            if (!pin.isCamera) {
                markers.add(pin)
            } else if (pin.icon == "active" || pin.icon == "activeMobile") {
                byPosition[pin.point] = pin
            } else if (!overview) {
                val site = byPosition[pin.point]
                if (site == null) byPosition[pin.point] = pin
                else if (pin.icon == "mobile" && site.icon == "camera") byPosition[pin.point] = site.copy(icon = pin.icon)
            }
        }
        markers.addAll(byPosition.values)
        return markers
    }
    private var lastCamera: RoadCamera? = null
    private var avatar = "arrow"
    private var focus = false
    private var slowOrbit = false
    private var focusTop = 0f
    private var focusBottom = 0f
    private var focusLeft = 0f
    private var focusRight = 0f
    private var speedMps = 0.0
    private var streetAccuracy = 0.0
    private var streetCourse: Double? = null
    private var approachingStop = false
    private var vehicleLights = 0
    private var vehiclePaint = 0
    private var vehicleDoors = 0
    private var performanceMode = true
    private var buildings3d = true
    private var satellite = false
    private var terrain = false
    private var traffic = false
    private var tomTom = false
    private var pins = emptyList<RoadPin>()
    private var cameraPins = emptyList<RoadPin>()
    private var merged = emptyList<RoadPin>()
    private var cameraDots: String? = null
    private var geometry = emptyList<RoadPoint>()
    private var routeTraffic: RouteTraffic? = null
    private var routeSource: String? = null
    private var access = emptyList<List<RoadPoint>>()
    private var alternatives = emptyList<List<RoadPoint>>()
    val fullRoute: List<RoadPoint> get() = geometry
    private var remaining = emptyList<RoadPoint>()
    private var overview = false

    fun decode(data: Map<*, *>, retainCamera: Boolean = false): RoadFrame {
        val camera = (data["camera"] as? List<*>)?.let {
            RoadCamera(it.point(0), it[2] as Double, it[3] as Double, it[4] as Double,
                it[5] as Boolean, it[6] as Boolean, (data["tourFlight"] as? Int)?.takeIf { id -> id > 0 })
        }
        if ("cameraDots" in data) cameraDots = data["cameraDots"] as? String
        if ("pins" in data || "cameraPins" in data || "cameraDots" in data) {
            fun decodePins(list: List<*>) = list.map {
                val pin = it as List<*>
                RoadPin(pin[0] as String, pin.point(1), pin[3] as String, pin[4] as Int, pin[5] as Double)
            }
            (data["pins"] as? List<*>)?.let { pins = decodePins(it) }
            (data["cameraPins"] as? List<*>)?.let { cameraPins = decodePins(it) }
            merged = mergeCameraPins(pins, cameraPins, cameraDots != null)
        }
        if ("path" in data) {
            geometry = checkedPath(data["path"])
            remaining = geometry
            // Fractions belong to this exact geometry, even when the new
            // selection happens to have the same number of vertices.
            routeTraffic = null
            routeSource = null
        }
        if ("routeTraffic" in data) {
            routeTraffic = RouteTraffic.read(geometry, data["routeTraffic"])
            routeSource = null
        }
        if ("routeSource" in data && geometry.isNotEmpty()) {
            routeSource = (data["routeSource"] as? String)?.trim()?.takeIf { label ->
                label.length in 1..48 && label.none { it.isISOControl() }
            }
        }
        if ("path" in data || "access" in data) {
            access = (data["access"] as? List<*>)?.take(2)?.mapNotNull { item ->
                if (item !is DoubleArray || item.size != 4) null
                else checkedPath(item).takeIf { it.size == 2 }
            }.orEmpty()
        }
        if ("alternatives" in data) {
            // Preserve the channel index even if one of the paths is invalid.
            alternatives = (data["alternatives"] as? List<*>)?.map(::checkedPath).orEmpty()
        }
        (data["routeOverview"] as? Boolean)?.let { overview = it }
        (data["tail"] as? List<*>)?.let { tail ->
            val count = tail.firstOrNull() as? Int ?: 0
            val lat = (tail.getOrNull(1) as? Number)?.toDouble()
            val lon = (tail.getOrNull(2) as? Number)?.toDouble()
            remaining = when {
                count == -1 -> geometry
                // A just-attached display may have missed the complete path.
                // Never build a list whose reads index before the first point.
                count !in 2..geometry.size || lat == null || lat !in -90.0..90.0 ||
                    lon == null || lon !in -180.0..180.0 -> emptyList()
                else -> {
                    val old = remaining as? RouteTail
                    val rest = if (old != null && old.size == count) old.rest
                        else geometry.subList(geometry.size - count + 1, geometry.size)
                    RouteTail(RoadPoint(lat, lon), rest, geometry)
                }
            }
        }
        if (camera != null) lastCamera = camera
        (data["performanceMode"] as? Boolean)?.let { performanceMode = it }
        (data["buildings3d"] as? Boolean)?.let { buildings3d = it }
        (data["satellite"] as? Boolean)?.let { satellite = it }
        (data["terrain"] as? Boolean)?.let { terrain = it }
        (data["traffic"] as? Boolean)?.let { traffic = it }
        (data["tomTom"] as? Boolean)?.let { tomTom = it }
        (data["avatar"] as? String)?.let {
            if (avatar != it) {
                vehiclePaint = 0
                vehicleDoors = 0
            }
            avatar = it
        }
        // A missing delta retains this model's colour. An explicit zero or
        // malformed value restores the original material, without ARGB wrap.
        if ("vehiclePaint" in data) {
            vehiclePaint = when (val rgb = data["vehiclePaint"]) {
                is Int -> if (rgb in 0..0xFFFFFF) rgb else 0
                is Long -> if (rgb in 0L..0xFFFFFFL) rgb.toInt() else 0
                else -> 0
            }
        }
        (data["focus"] as? Boolean)?.let { focus = it }
        (data["slowOrbit"] as? Boolean)?.let { slowOrbit = it }
        if (!focus) slowOrbit = false
        fun inset(key: String) = (data[key] as? Number)?.toFloat()?.takeIf { it.isFinite() && it >= 0f }
        inset("focusTop")?.let { focusTop = it }
        inset("focusBottom")?.let { focusBottom = it }
        inset("focusLeft")?.let { focusLeft = it }
        inset("focusRight")?.let { focusRight = it }
        if ("streetAccuracy" in data) {
            streetAccuracy = (data["streetAccuracy"] as? Number)?.toDouble()
                ?.takeIf { it in .1..30.0 } ?: 0.0
            streetCourse = (data["streetCourse"] as? Number)?.toDouble()
                ?.takeIf { streetAccuracy > 0 && it in 0.0..360.0 }
        }
        if ("speedMps" in data) {
            speedMps = (data["speedMps"] as? Number)?.toDouble()
                ?.takeIf { it.isFinite() && it in 0.0..100.0 } ?: 0.0
        }
        if ("vehicleDoors" in data) {
            val mask = data["vehicleDoors"] as? Int
            vehicleDoors = if (mask != null && mask in 0..31) mask and DoorPose.maskFor(avatar) else 0
        }
        if ("vehicleLights" in data) {
            vehicleLights = (data["vehicleLights"] as? Number)?.toInt()?.takeIf { it in 0..31 } ?: 0
        }
        (data["approachingStop"] as? Boolean)?.let { approachingStop = it }
        // Phone and projection have separate delta streams. A tap remains
        // local to one display, while trip and signal events reach both.
        return RoadFrame(if (retainCamera) lastCamera else camera, merged, remaining,
            avatar, focus, focusTop, focusBottom, speedMps, approachingStop,
            vehicleLights = vehicleLights, vehiclePaint = vehiclePaint, vehicleDoors = vehicleDoors,
            slowOrbit = slowOrbit, performanceMode = performanceMode, alternatives = alternatives,
            buildings3d = buildings3d, satellite = satellite, terrain = terrain, traffic = traffic,
            tomTom = tomTom, routeTraffic = routeTraffic, routeSource = routeSource,
            cameraDots = cameraDots, streetAccuracy = streetAccuracy, streetCourse = streetCourse,
            access = access, focusLeft = focusLeft, focusRight = focusRight,
            guidance = !overview && remaining is RouteTail)
    }

    private fun checkedPath(value: Any?): List<RoadPoint> {
        val coords = value as? DoubleArray ?: return emptyList()
        if (coords.size < 4 || coords.size % 2 != 0) return emptyList()
        return List(coords.size / 2) {
            val lat = coords[2 * it]
            val lon = coords[2 * it + 1]
            if (lat !in -90.0..90.0 || lon !in -180.0..180.0) return emptyList()
            RoadPoint(lat, lon)
        }
    }

    private fun List<*>.point(i: Int) = RoadPoint(get(i) as Double, get(i+1) as Double)

}

// Keep the unchanged suffix identical across fixes on the same road segment.
// MapLibre can then update just the short approach stroke at GPS frequency.
internal class RouteTail(
    private val head: RoadPoint,
    val rest: List<RoadPoint>,
    // Immutable original path shared by all fixes until the next reroute.
    val original: List<RoadPoint>? = null
) : AbstractList<RoadPoint>() {
    override val size get() = 1 + rest.size
    override fun get(index: Int) = if (index == 0) head else rest[index - 1]
}

internal fun List<RoadPoint>.routeRest(): List<RoadPoint> = when {
    size <= 2 -> emptyList()
    this is RouteTail -> rest
    else -> subList(1, size)
}
