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
// Both SDKs place the same point on the bitmap at the geographic coordinate.
// Horizontal alignment is always centred, independent of heading and tilt.
enum class RoadAnchor(val y: Float, val alignment: String) {
    CENTER(.5f, "center"), BOTTOM(1f, "bottom")
}

data class RoadPin(val id: String, val point: RoadPoint, val icon: String, val level: Int, val rotation: Double) {
    val anchor: RoadAnchor get() = if (icon == "goal") RoadAnchor.BOTTOM else RoadAnchor.CENTER
}
data class RoadCamera(
    val target: RoadPoint, val zoom: Double, val bearing: Double, val tilt: Double,
    val ahead: Boolean, val animate: Boolean
)
data class RoadFrame @JvmOverloads constructor(
    val camera: RoadCamera?, val pins: List<RoadPin>, val route: List<RoadPoint>,
    val avatar: String = "arrow", val focus: Boolean = false,
    val focusTop: Float = 0f, val focusBottom: Float = 0f,
    val speedMps: Double = 0.0, val approachingStop: Boolean = false,
    val parkedOrbit: Boolean = false, val vehicleLights: Int = 0,
    val vehiclePaint: Int = 0, val vehicleDoors: Int = 0
)

interface RoadEvents {
    fun gesture()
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
    fun lowMemory() {}
}

/**
 * A platform view can receive down, move and up events late in a batch.
 * Use input timestamps and travel distance, so a delayed swipe cannot drop
 * a destination pin. All events still reach the SDK for pan and pinch.
 */
class RoadTouch(context: Context, private val select: (Float, Float) -> Unit) : FrameLayout(context) {
    private val slop = ViewConfiguration.get(context).scaledTouchSlop.toFloat()
    private var start: Long? = null
    internal var closeFocus: (() -> Boolean)? = null
    private var consumed = false
    private var x = 0f
    private var y = 0f

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            start = null
            consumed = closeFocus?.invoke() == true
        }
        // Consume the whole dismissal gesture. The SDK must never receive
        // a stray finger-up, nor should a long press select a destination.
        if (consumed) {
            if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) {
                consumed = false
            }
            return true
        }
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                start = event.eventTime
                x = event.x
                y = event.y
            }
            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_POINTER_DOWN -> start = null
            MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                val dx = event.x - x
                val dy = event.y - y
                if (dx * dx + dy * dy > slop * slop) start = null
                if (event.actionMasked == MotionEvent.ACTION_UP) {
                    val began = start
                    start = null
                    if (began != null && event.eventTime - began >= ViewConfiguration.getLongPressTimeout()) {
                        select(x, y)
                    }
                }
            }
        }
        return super.dispatchTouchEvent(event)
    }
}

class RoadFactory(private val owner: LifecycleOwner, private val messenger: BinaryMessenger, private val access: NavigationAccess) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        RoadBridge(context, owner, MethodChannel(messenger, "priocar/road/$viewId"),
            access.enabled && (args as? Map<*, *>)?.get("google") == true,
            (args as? Map<*, *>)?.get("night") == true)
}

/** Match the activity lifecycle even if Flutter removes a map while resumed. */
private class RoadBridge(
    context: Context, private val owner: LifecycleOwner, private val channel: MethodChannel, google: Boolean, night: Boolean
) : PlatformView, DefaultLifecycleObserver, RoadEvents {
    private var started = false
    private var resumed = false
    private var disposed = false
    private var listening = false
    private var state: String? = null
    private val map: RoadSurface = if (google) GoogleRoad(context, this) else NativeRoad(context, this, night)
    private val frames = RoadFrames()

    init {
        owner.lifecycle.addObserver(this)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "appearance" && map is NativeRoad && !disposed) {
                map.appearance(call.arguments == true)
                result.success(null)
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

    override fun gesture() = send("gesture")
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
    private var lastCamera: RoadCamera? = null
    private var avatar = "arrow"
    private var focus = false
    private var focusTop = 0f
    private var focusBottom = 0f
    private var speedMps = 0.0
    private var approachingStop = false
    private var vehicleLights = 0
    private var vehiclePaint = 0
    private var vehicleDoors = 0
    private var pins = emptyList<RoadPin>()
    private var geometry = emptyList<RoadPoint>()
    private var remaining = emptyList<RoadPoint>()

    fun decode(data: Map<*, *>, retainCamera: Boolean = false): RoadFrame {
        val camera = (data["camera"] as? List<*>)?.let {
            RoadCamera(it.point(0), it[2] as Double, it[3] as Double, it[4] as Double,
                it[5] as Boolean, it[6] as Boolean)
        }
        (data["pins"] as? List<*>)?.let { list ->
            pins = list.map {
                val pin = it as List<*>
                RoadPin(pin[0] as String, pin.point(1), pin[3] as String, pin[4] as Int, pin[5] as Double)
            }
        }
        (data["path"] as? DoubleArray)?.let { coords ->
            geometry = List(coords.size / 2) { RoadPoint(coords[2*it], coords[2*it + 1]) }
            remaining = geometry
        }
        (data["tail"] as? List<*>)?.let { tail ->
            val count = tail[0] as Int
            remaining = when {
                count < 0 -> geometry
                count < 2 -> emptyList()
                else -> RouteTail(geometry, tail.point(1), count)
            }
        }
        if (camera != null) lastCamera = camera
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
        fun inset(key: String) = (data[key] as? Number)?.toFloat()?.takeIf { it.isFinite() && it >= 0f }
        inset("focusTop")?.let { focusTop = it }
        inset("focusBottom")?.let { focusBottom = it }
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
        // Each screen owns its focus state. A parked animation can only
        // be requested by the Android Auto host, never through this channel.
        return RoadFrame(if (retainCamera) lastCamera else camera, pins, remaining,
            avatar, focus, focusTop, focusBottom, speedMps, approachingStop,
            vehicleLights = vehicleLights, vehiclePaint = vehiclePaint, vehicleDoors = vehicleDoors)
    }

    private fun List<*>.point(i: Int) = RoadPoint(get(i) as Double, get(i+1) as Double)

    // The projected position is followed by unchanged vertices from the route.
    private class RouteTail(
        private val path: List<RoadPoint>, private val head: RoadPoint, override val size: Int
    ) : AbstractList<RoadPoint>() {
        override fun get(index: Int) = if (index == 0) head else path[path.size - size + index]
    }

}
