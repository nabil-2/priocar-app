package de.nabil.priocar

import android.animation.ValueAnimator
import android.graphics.PointF
import android.os.SystemClock
import android.view.View
import android.widget.FrameLayout
import kotlin.math.min
import kotlin.math.roundToInt

/** Screen padding is in physical pixels. Zoom uses a 256-pixel world at z0. */
internal data class MapAim(
    val point: RoadPoint, val zoom: Double, val bearing: Double, val tilt: Double,
    val top: Double, val bottom: Double
) {
    fun towards(end: MapAim, t: Double): MapAim {
        if (t >= 1.0) return end
        fun mix(a: Double, b: Double) = a + (b - a) * t
        fun angle(a: Double, b: Double) = a + wrapDegrees(b - a) * t
        return MapAim(
            RoadPoint(mix(point.lat, end.point.lat), wrapDegrees(angle(point.lon, end.point.lon))),
            mix(zoom, end.zoom), angle(bearing, end.bearing), mix(tilt, end.tilt),
            mix(top, end.top), mix(bottom, end.bottom)
        )
    }

    private fun wrapDegrees(value: Double) = ((value + 180) % 360 + 360) % 360 - 180
}

/** Camera-only controller shared by the independent phone maps. Navigation,
 * lane matching and route geometry never see these interpolated positions. */
internal class RoadAvatar(
    private val host: RoadTouch,
    private val events: RoadEvents,
    private val snapshot: () -> MapAim?,
    private val move: (MapAim) -> Unit,
    private val refresh: () -> Unit,
    private val fallback: (Boolean) -> Unit
) : View.OnAttachStateChangeListener {
    private val dp = host.resources.displayMetrics.density
    private var model: AvatarView? = null
    private var signal: FocusSignal? = null
    private var id = "arrow"
    private var driver: RoadPin? = null
    private var road: RoadCamera? = null
    private var enabled = false
    private var disposed = false
    private var requested = false
    private var dismissed = false
    private var top = 0f
    private var bottom = 0f
    private var start: MapAim? = null
    private var initial: MapAim? = null
    private var closing = false
    private var amount = 0f
    private var fromAmount = 0f
    // An instrumentation renderer can step the same animation one frame at
    // a time. Normal maps always follow uptime and the display vsync.
    internal var frameTimeMillis: Long? = null
    private var began = 0L
    private var previous = 0L
    private var queued = false
    private var pixels = false
    private var showing = false
    private var lastPixel: PointF? = null
    private var firstPixel: PointF? = null
    private val tick = Runnable {
        queued = false
        advance()
    }
    val active get() = start != null
    val hasPixels get() = showing && pixels
    val selected get() = id != "arrow" && driver != null
    // Once docked, the map coordinate can be far outside the viewport.
    // Avoid projecting it on every SDK callback and every animation frame.
    val docked get() = enabled && amount * 1.5f >= 1f && signal?.visibility == View.VISIBLE

    init {
        host.addOnAttachStateChangeListener(this)
        host.closeFocus = {
            val consume = active || (requested && !dismissed)
            if (consume && !closing && !dismissed) {
                dismissed = true
                reconcile()
                events.gesture()
            }
            consume
        }
    }

    /** Phone scene updates are deltas. Keep recording the *normal* camera
     * during inspection so a route or position change is honored on return. */
    fun accept(frame: RoadFrame, allowFocus: Boolean = true) {
        frame.camera?.let { road = it }
        driver = frame.pins.firstOrNull { it.id == "car" }
        id = frame.avatar
        if (id != "arrow" && id !in AvatarMesh.models) id = "arrow"
        if (!selected) hideModel()
        top = frame.focusTop * dp
        bottom = frame.focusBottom * dp
        requested = allowFocus && frame.focus && selected
        if (!frame.focus) dismissed = false
        reconcile()
    }

    fun gesture() {
        road = null
        if (!active) return
        dismissed = true
        reconcile()
    }

    private fun reconcile() {
        if (!enabled || disposed || !host.isAttachedToWindow || host.height == 0 || host.width == 0) return
        val enter = requested && !dismissed
        if (enter == (active && !closing)) return
        val actual = snapshot() ?: return
        if (!active) {
            initial = actual
            firstPixel = lastPixel
        }
        start = actual
        closing = !enter
        fromAmount = amount
        began = frameTimeMillis ?: SystemClock.uptimeMillis()
        previous = 0L
        schedule()
    }

    fun ready() {
        reconcile()
        if (!active) return
        if (frameTimeMillis == null) schedule() else advance()
    }

    private fun schedule() {
        if (frameTimeMillis != null || disposed || queued || !enabled || !host.isAttachedToWindow) return
        queued = true
        host.postOnAnimation(tick)
    }

    private fun advance() {
        val origin = start ?: return
        if (disposed || !enabled || !host.isAttachedToWindow) return
        val now = frameTimeMillis ?: SystemClock.uptimeMillis()
        // Avoid driving either map renderer faster than the orbit needs.
        if (previous != 0L && now - previous < 28) {
            schedule()
            return
        }
        // Measure from the request, including any missed vsyncs. A busy GPU
        // must never extend the return to navigation once the vehicle moves.
        val elapsed = (now - began) / 1000.0
        previous = now
        val animated = frameTimeMillis != null || ValueAnimator.areAnimatorsEnabled()
        val duration = if (closing) .56 else 1.05
        val t = if (animated) (elapsed / duration).coerceIn(0.0, 1.0) else 1.0
        val ease = t * t * (3 - 2 * t)
        amount = fromAmount + ((if (closing) 0f else 1f) - fromAmount) * ease.toFloat()
        val normal = road
        val car = driver
        val target = when {
            closing || car == null -> if (normal == null) initial ?: origin else MapAim(
                normal.target, normal.zoom, normal.bearing, normal.tilt,
                if (normal.ahead) host.height * .38 else 0.0, 0.0
            )
            else -> {
                val angle = if (animated) orbitDegrees(elapsed) else 32.0
                MapAim(car.point, 20.35, (origin.bearing + angle + 360.0) % 360, 60.0,
                    insetTop().toDouble(), insetBottom().toDouble())
            }
        }
        val finished = closing && t >= 1.0
        if (finished) {
            start = null
            initial = null
            closing = false
            firstPixel = null
            signal?.visibility = View.INVISIBLE
        }
        move(origin.towards(target, ease))
        if (finished) {
            // Both maps reproject synchronously in move(). Also pick up the
            // settled bearing on the next display frame, even when GPS is idle.
            host.postOnAnimation {
                if (!active && !disposed && enabled && host.isAttachedToWindow) refresh()
            }
        } else if (animated) schedule()
    }

    // One lap in 8.6 seconds, then gently settle to a 40-second lap.
    private fun orbitDegrees(s: Double): Double {
        val speed = 360 / 8.6
        if (s <= 8.6) return s * speed
        val extra = s - 8.6
        val ramp = min(extra, 1.6)
        return 360 + 9 * extra + (speed - 9) * ramp * (1 - ramp / 3.2)
    }

    private fun insetTop() = top.coerceIn(0f, host.height * .6f)
    private fun insetBottom() = bottom.coerceIn(0f, host.height * .25f)

    /** Called with actual SDK-projected coordinates, also during a gesture
     * or SDK camera ease. A failed/late GL frame leaves the 2D pin visible. */
    fun place(pixel: PointF?, bearing: Double, tilt: Double, night: Boolean) {
        val car = driver
        if (!enabled || disposed || !selected || car == null || !host.isAttachedToWindow) {
            hideModel()
            return
        }
        val normal = 56f * dp
        val available = min(host.width.toFloat(), host.height - insetTop() - insetBottom())
        val diameter = normal + (available * .94f - normal) * amount
        if (pixel == null || !pixel.x.isFinite() || !pixel.y.isFinite() ||
            host.width <= 0 || host.height <= 0 || pixel.x < -diameter || pixel.y < -diameter ||
            pixel.x > host.width + diameter || pixel.y > host.height + diameter) {
            // A pan can cross the edge repeatedly. Keep the texture and its
            // worker alive without issuing GL requests for an off-screen car.
            model?.visibility = View.INVISIBLE
            return
        }
        val view = model ?: AvatarView(host.context).also { view ->
            model = view
            view.onReady = { ready ->
                if (!disposed && model === view) {
                    pixels = ready && showing
                    fallback(!hasPixels)
                }
            }
            // Keep the live signal above the selected car, even when the
            // selection changes between two fixes.
            host.addView(view, signal?.let(host::indexOfChild) ?: -1, FrameLayout.LayoutParams(-1, -1))
        }
        showing = true
        view.visibility = View.VISIBLE
        view.pose(id, pixel.x, pixel.y, diameter, (car.rotation - bearing).toFloat(),
            tilt.toFloat(), night)
    }

    /** True when a single live focus signal replaces the small map icon. */
    fun light(pin: RoadPin?, pixel: PointF?): Boolean {
        if (pin == null || amount <= 0f || !enabled || disposed) {
            signal?.visibility = View.INVISIBLE
            if (amount <= 0f) lastPixel = pixel
            if (pin == null) firstPixel = null
            return false
        }
        val space = host.height - insetTop() - insetBottom()
        // Short maps have a horizontal row of controls at bottom right.
        val size = min(min(96f * dp, space * .35f), (space - 48f * dp) * .85f)
        if (size < 22f * dp) {
            signal?.visibility = View.INVISIBLE
            return false
        }
        val lamp = signal ?: FocusSignal(host.context).also {
            signal = it
            host.addView(it, FrameLayout.LayoutParams((54 * dp).roundToInt(), (96 * dp).roundToInt()))
        }
        val t = (amount * 1.5f).coerceAtMost(1f)
        val x = host.width - size * .43f
        val y = insetTop() + size * .61f
        val point = if (closing) pixel else firstPixel ?: pixel
        val fromX = point?.x?.takeIf { it.isFinite() }?.coerceIn(-size, host.width + size) ?: x
        val fromY = point?.y?.takeIf { it.isFinite() }?.coerceIn(-size, host.height + size) ?: y
        lamp.display(pin.icon, fromX + (x - fromX) * t, fromY + (y - fromY) * t,
            42f * dp * (1 - t) + size * t)
        return true
    }

    private fun hideModel() {
        if (!showing) return
        showing = false
        pixels = false
        model?.hide()
        fallback(true)
    }

    private fun suspendFrames() {
        host.removeCallbacks(tick)
        queued = false
        previous = 0L
        signal?.visibility = View.INVISIBLE
        hideModel()
    }

    fun resume() {
        enabled = true
        ready()
    }

    fun pause() {
        enabled = false
        suspendFrames()
    }

    override fun onViewAttachedToWindow(v: View) {
        ready()
        if (enabled && selected) host.post {
            if (enabled && !disposed && host.isAttachedToWindow) refresh()
        }
    }
    override fun onViewDetachedFromWindow(v: View) = suspendFrames()

    fun dispose() {
        disposed = true
        host.closeFocus = null
        host.removeOnAttachStateChangeListener(this)
        host.removeCallbacks(tick)
        model?.onReady = null
        model?.dispose()
        model = null
        signal = null
        start = null
    }
}
