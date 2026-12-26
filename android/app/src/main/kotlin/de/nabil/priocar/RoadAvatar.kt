package de.nabil.priocar

import android.animation.ValueAnimator
import android.graphics.PointF
import android.graphics.Rect
import android.os.SystemClock
import android.view.Choreographer
import android.view.View
import android.widget.FrameLayout
import kotlin.math.*

/** Screen padding is in physical pixels. Zoom uses a 256-pixel world at z0. */
internal data class MapAim(
    val point: RoadPoint, val zoom: Double, val bearing: Double, val tilt: Double,
    val top: Double, val bottom: Double, val left: Double = 0.0, val right: Double = 0.0
) {
    fun towards(end: MapAim, t: Double, turn: Double = wrapDegrees(end.bearing - bearing)): MapAim {
        if (t >= 1.0) return end
        fun mix(a: Double, b: Double) = a + (b - a) * t
        fun angle(a: Double, b: Double) = a + wrapDegrees(b - a) * t
        return MapAim(
            RoadPoint(mix(point.lat, end.point.lat), wrapDegrees(angle(point.lon, end.point.lon))),
            mix(zoom, end.zoom), bearing + turn * t, mix(tilt, end.tilt),
            mix(top, end.top), mix(bottom, end.bottom), mix(left, end.left), mix(right, end.right)
        )
    }

}

internal fun wrapDegrees(value: Double) = ((value + 180) % 360 + 360) % 360 - 180

/** Keep an exit on the same side of the car even if the live heading
 * oscillates across the point opposite the selected view. */
internal class ReturnTurn(private val from: Double) {
    private var delta = 0.0
    fun towards(bearing: Double): Double {
        delta += wrapDegrees(bearing - from - delta)
        return delta
    }
}

internal data class OrbitAngle(val bearing: Double, val pitch: Double) {
    fun drag(dx: Float, dy: Float, width: Float, height: Float): OrbitAngle {
        if (!dx.isFinite() || !dy.isFinite() || width <= 0f || height <= 0f) return this
        // Drag the visible side of the model with the finger. MapLibre and
        // the vehicle share a lens, including the 60 degree pitch ceiling.
        return OrbitAngle(wrapDegrees(bearing + 180.0 * dx / width),
            (pitch - 80.0 * dy / height).coerceIn(0.0, 60.0))
    }
}

/** Use the display's presentation clock, independent of how late the UI
 * thread starts work. The film fixture drives the same clock explicitly. */
internal class AvatarTiming {
    private var began = 0L
    private var previous = Long.MIN_VALUE
    private var rampStart = 0L
    private var duration = 1L

    fun begin(now: Long, seconds: Double, hold: Double = 0.0) {
        began = now
        previous = Long.MIN_VALUE
        rampStart = now + (hold * 1e9).roundToLong()
        duration = (seconds * 1e9).roundToLong()
    }

    fun due(now: Long, performanceMode: Boolean = true): Boolean {
        // Full detail follows each distinct vsync. A 32 ms floor in the
        // lighter profile accepts every 2nd/3rd/4th vsync at 60/90/120 Hz,
        // with tolerance for display clock rounding. Always use elapsed time.
        if (now <= previous) return false
        if (!performanceMode && previous != Long.MIN_VALUE && now - previous < 32_000_000L) return false
        previous = now
        return true
    }

    fun elapsed(now: Long) = (now - began).coerceAtLeast(0L) * 1e-9
    fun progress(now: Long) = ((now - rampStart).toDouble() / duration).coerceIn(0.0, 1.0)

    // A faster departure shortens the remaining camera move. Switching
    // durations against the original start time would teleport the camera.
    fun expedite(now: Long, seconds: Double) {
        val faster = (seconds * 1e9).roundToLong()
        if (faster >= duration) return
        rampStart = now - (progress(now) * faster).roundToLong()
        duration = faster
    }
}

/** Camera-only controller shared by the phone and car maps. Navigation,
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
    var ground: VehicleLayer? = null
    private var model: AvatarView? = null
    private var signal: FocusSignal? = null
    private var id = "arrow"
    private var vehicleLights = 0
    private var vehiclePaint = 0
    private var vehicleDoors = 0
    private var performanceMode = true
    private var driver: RoadPin? = null
    val driverPoint: RoadPoint? get() = driver?.point
    private var road: RoadCamera? = null
    private var transfer = false
    private var enabled = false
    private var disposed = false
    private enum class Mode { FOLLOW, APPROACH, CLOSE }
    private var requested = Mode.FOLLOW
    private var mode = Mode.FOLLOW
    private var projected = false
    private var slowRequested = false
    private var slow = false
    private var dockX = 0f
    private var dockY = 0f
    private var dockSize = 0f
    private var manual: OrbitAngle? = null
    private var returning: ReturnTurn? = null
    private var exitSeconds = .82
    private val viewport = Rect()
    private val wheels = WheelTravel()
    private var sampledDistance = 0f
    private var dismissed = false
    private var top = 0f
    private var bottom = 0f
    private var left = 0f
    private var right = 0f
    private var start: MapAim? = null
    private var initial: MapAim? = null
    private val closing get() = mode == Mode.FOLLOW
    private var amount = 0f
    private var fromAmount = 0f
    // An instrumentation renderer can step the same animation one frame at
    // a time. Normal maps always follow uptime and the display vsync.
    internal var frameTimeNanos: Long? = null
    internal var frameTimeMillis: Long?
        get() = frameTimeNanos?.let { (it + 500_000L) / 1_000_000L }
        set(value) { frameTimeNanos = value?.times(1_000_000L) }
    private val timing = AvatarTiming()
    private val display = Choreographer.getInstance()
    private var queued = false
    private var pixels = false
    private var showing = false
    private var lastPixel: PointF? = null
    private var firstPixel: PointF? = null
    private val tick = Choreographer.FrameCallback { frameNanos ->
        queued = false
        advance(frameNanos)
    }
    val active get() = start != null
    val hasPixels get() = showing && pixels
    val selected get() = id != "arrow" && driver != null
    // Once docked, the map coordinate can be far outside the viewport.
    // Avoid projecting it on every SDK callback and every animation frame.
    // The automatic approach only moves the car partway into focus.
    // Its phone signal must still make it all the way to the safe dock.
    private val lampFraction get() = if (projected) amount * 1.5f else amount / .52f
    val docked get() = enabled && lampFraction >= 1f && signal?.visibility == View.VISIBLE

    init {
        host.addOnAttachStateChangeListener(this)
        host.closeFocus = { active || (requested != Mode.FOLLOW && !dismissed) }
        host.dragFocus = { dx, dy -> rotate(dx, dy) }
        host.dismissFocus = {
            if (!closing && !dismissed) {
                dismissed = true
                reconcile()
                // A tap during the small approach zoom cancels only that
                // effect. Only an actual close-up needs dismissing in Dart.
                if (requested == Mode.CLOSE) events.gesture()
            }
        }
    }

    /** A drag takes over from the frame actually visible, even part way
     * through the entrance. It never pans the map away from the vehicle. */
    internal fun rotate(dx: Float, dy: Float): Boolean {
        if (!enabled || disposed || !active || mode != Mode.CLOSE || dismissed ||
            !selected) return false
        if (!dx.isFinite() || !dy.isFinite() || (dx == 0f && dy == 0f)) return false
        val angle = manual ?: snapshot()?.let { OrbitAngle(it.bearing, it.tilt) } ?: return false
        val width = (host.width - insetLeft() - insetRight()).toFloat().coerceIn(96f * dp, 520f * dp)
        val height = (host.height - insetTop() - insetBottom()).coerceIn(96f * dp, 440f * dp)
        manual = angle.drag(dx, dy, width, height)
        ready()
        return true
    }

    private fun time() = frameTimeMillis ?: SystemClock.uptimeMillis()
    private fun nanos() = frameTimeNanos ?: System.nanoTime()

    fun viewport(area: Rect) {
        viewport.set(area)
        if (active) ready()
    }

    /** The handheld and projected scenes have independent lifecycle and focus.
     * Always retain the latest navigation pose for the return to following. */
    fun accept(frame: RoadFrame, projected: Boolean = false) {
        this.projected = projected
        val profileChanged = performanceMode != frame.performanceMode
        performanceMode = frame.performanceMode
        frame.camera?.let { road = it }
        driver = frame.pins.firstOrNull { it.id == "car" }
        id = frame.avatar.takeIf { it in AvatarMesh.models } ?: "arrow"
        vehicleLights = if (selected && frame.vehicleLights in 0..31) frame.vehicleLights else 0
        vehiclePaint = if (selected && frame.vehiclePaint in 0..0xFFFFFF) frame.vehiclePaint else 0
        vehicleDoors = if (selected && frame.speedMps in 0.0..0.42 && frame.vehicleDoors in 0..31)
            frame.vehicleDoors and DoorPose.maskFor(id) else 0
        if (!selected) hideModel()
        top = frame.focusTop * dp
        bottom = frame.focusBottom * dp
        left = if (projected) 0f else frame.focusLeft * dp
        right = if (projected) 0f else frame.focusRight * dp
        val speed = if (selected) frame.speedMps else 0.0
        val now = time()
        val wasRolling = wheels.rolling(now)
        wheels.sample(now, speed)
        if (profileChanged || !wasRolling || !wheels.rolling(now)) sampledDistance = wheels.distance(now)
        slowRequested = frame.slowOrbit
        requested = when {
            !selected -> Mode.FOLLOW
            frame.focus -> Mode.CLOSE
            frame.approachingStop && speed <= 2.25 -> Mode.APPROACH
            else -> Mode.FOLLOW
        }
        if (requested == Mode.FOLLOW) dismissed = false
        reconcile()
        if (wheels.rolling(now)) schedule()
    }

    fun gesture() {
        road = null
        if (!active) return
        dismissed = true
        reconcile()
    }

    /** A compass or pitch tap takes over the current lens immediately.
     * A pending approach or return must not fly back over the new view. */
    fun releaseCamera(): Boolean {
        if (requested == Mode.CLOSE && !dismissed) return false
        road = null
        dismissed = requested != Mode.FOLLOW
        if (active) {
            mode = Mode.FOLLOW
            start = null
            initial = null
            firstPixel = null
            returning = null
            manual = null
            amount = 0f
            signal?.visibility = View.INVISIBLE
        }
        return true
    }

    private fun reconcile() {
        if (!enabled || disposed || !host.isAttachedToWindow || host.height == 0 || host.width == 0) return
        val next = if (dismissed) Mode.FOLLOW else requested
        if (next == mode) return
        val actual = snapshot() ?: return
        if (!active) {
            dockSize = 0f
            initial = actual
            firstPixel = lastPixel
        }
        start = actual
        // Opening the orbit from a distant pan, or choosing a destination
        // during a close-up, must not sweep across town at street-level zoom.
        val destination = if (next == Mode.FOLLOW) road?.target else driver?.point
        transfer = destination != null && CameraPath(actual, actual.copy(point = destination),
            host.width.toDouble() / dp).metres > 60
        val pullAway = next == Mode.FOLLOW && mode == Mode.CLOSE && !dismissed &&
            wheels.speed in .42..3.0
        val wasManual = manual != null
        manual = null
        mode = next
        slow = next == Mode.CLOSE && slowRequested
        returning = if (closing) ReturnTurn(actual.bearing) else null
        val turn = abs(wrapDegrees((road?.bearing ?: initial?.bearing ?: actual.bearing) - actual.bearing))
        exitSeconds = if (wasManual) .82 + .44 * (turn / 180).pow(2) else .82
        fromAmount = amount
        val duration = when {
            transfer && closing -> 1.4
            pullAway -> 1.22
            closing -> if (wheels.speed > 3.0) .45 else exitSeconds
            mode == Mode.APPROACH -> 1.35
            else -> 1.68 - .5 * fromAmount
        }
        timing.begin(nanos(), duration, if (pullAway) .18 else 0.0)
        schedule()
    }

    fun ready() {
        reconcile()
        if (!active && !wheels.rolling(time())) return
        if (frameTimeNanos == null) schedule() else advance(nanos())
    }

    private fun schedule() {
        if (frameTimeNanos != null || disposed || queued || !enabled || !host.isAttachedToWindow) return
        queued = true
        display.postFrameCallback(tick)
    }

    private fun advance(frameNanos: Long) {
        if (disposed || !enabled || !host.isAttachedToWindow) return
        val now = time()
        val rolling = wheels.rolling(now)
        val origin = start
        if (origin == null) {
            // On a normal map the icon is small. Only update the wheel pose,
            // without moving the map camera or forcing a new GPS calculation.
            if (rolling && timing.due(frameNanos, performanceMode)) {
                sampledDistance = wheels.distance(now)
                model?.roll(sampledDistance)
            }
            if (rolling) schedule()
            return
        }
        if (!timing.due(frameNanos, performanceMode)) {
            schedule()
            return
        }
        sampledDistance = wheels.distance(now)
        val elapsed = timing.elapsed(frameNanos)
        val animate = frameTimeNanos != null || ValueAnimator.areAnimatorsEnabled()
        // Show the first turns of the wheels as the vehicle starts to creep.
        // On rapid acceleration, invalid GPS or manual dismissal return promptly.
        if (closing && !transfer) {
            if (wheels.speed > 3.0) timing.expedite(frameNanos, .45)
            else if (!rolling || wheels.speed < .42) timing.expedite(frameNanos, exitSeconds)
        }
        val t = if (animate) timing.progress(frameNanos) else 1.0
        val ease = t * t * (3 - 2 * t)
        val endAmount = when (mode) {
            Mode.FOLLOW -> 0f
            Mode.APPROACH -> .52f
            Mode.CLOSE -> 1f
        }
        amount = fromAmount + (endAmount - fromAmount) * ease.toFloat()
        val normal = road
        val car = driver
        val angle = manual
        val target = when {
            closing || car == null || !selected -> if (normal == null) initial ?: origin else MapAim(
                normal.target, normal.zoom, normal.bearing, normal.tilt,
                safeTop() + if (normal.ahead) safeHeight() * .38 else 0.0,
                safeBottom().toDouble(), safeLeft().toDouble(), safeRight().toDouble()
            )
            else -> {
                val approaching = mode == Mode.APPROACH
                val size = VehicleCamera.sizes.getValue(id)
                val width = usable()
                val bearing = when {
                    approaching -> normal?.bearing ?: origin.bearing
                    angle != null -> angle.bearing
                    !animate -> car.rotation + 38.0
                    slow -> origin.bearing + VehicleCamera.slowOrbit(elapsed)
                    else -> origin.bearing + VehicleCamera.orbit(elapsed)
                }
                // A gentle push toward the narrower end-on views. Move the
                // physical map camera too, keeping the contact patches fixed.
                val endOn = cos(Math.toRadians(bearing - car.rotation)).pow(2)
                val push = if (approaching || !animate) 1.0 else 1 + .067 * endOn
                val pitch = angle?.pitch ?: if (approaching) 55.0 else 60.0 - 4.0 * endOn
                val zoom = VehicleCamera.zoom(car.point.lat, width * push / dp, size.length)
                val rise = width * push * .705 * size.midHeight / size.length * sin(Math.toRadians(pitch))
                // During final braking keep the view facing along the route.
                // Full magnification and rotation require a confirmed stop.
                MapAim(car.point, if (approaching) min(zoom - 1.04, 21.3) else zoom,
                    (bearing + 360.0) % 360, pitch,
                    insetTop() + if (approaching) safeHeight() * .19 else 2 * rise,
                    insetBottom().toDouble(), insetLeft().toDouble(), insetRight().toDouble())
            }
        }
        val finished = closing && t >= 1.0
        if (finished) {
            start = null
            initial = null
            firstPixel = null
            signal?.visibility = View.INVISIBLE
        }
        val turn = returning?.towards(target.bearing)
        val base = if (turn == null) origin.towards(target, ease) else origin.towards(target, ease, turn)
        val pose = if (transfer && t < 1.0) {
            val path = CameraPath(origin, target, usable().toDouble() / dp).at(ease)
            base.copy(point = path.point, zoom = path.zoom)
        } else base
        // The finger controls only the angles. The zoom, vehicle position
        // and padding keep completing the original move without a restart.
        move(if (angle == null) pose else pose.copy(
            bearing = (angle.bearing + 360) % 360, tilt = angle.pitch))
        if (finished) {
            host.postOnAnimation {
                if (!active && !disposed && enabled && host.isAttachedToWindow) refresh()
            }
        }
        if (rolling || (!finished && animate && (t < 1 || mode == Mode.CLOSE && angle == null))) schedule()
    }

    private fun safe() = !viewport.isEmpty && viewport.right <= host.width && viewport.bottom <= host.height
    private fun side(value: Float) = value.coerceIn(0f, host.width * .45f).roundToInt()
    private fun safeLeft() = if (safe()) viewport.left else 0
    private fun safeRight() = if (safe()) host.width - viewport.right else 0
    private fun insetLeft() = safeLeft() + side(left)
    private fun insetRight() = safeRight() + side(right)
    private fun safeTop() = if (safe()) viewport.top else 0
    private fun safeBottom() = if (safe()) host.height - viewport.bottom else 0
    private fun safeHeight() = host.height - safeTop() - safeBottom()
    private fun usable(): Float {
        val width = host.width - insetLeft() - insetRight()
        val height = host.height - insetTop() - insetBottom()
        // Keep a real stretch of pavement around the model on wide car
        // displays. The map renderer has a finite maximum stroke width.
        return minOf(width.toFloat(), height * 1.26f, 450f * dp).coerceAtLeast(56f * dp)
    }

    private fun insetTop() = safeTop() + top.coerceIn(0f, safeHeight() * .6f)
    private fun insetBottom() = safeBottom() + bottom.coerceIn(0f, safeHeight() * .25f)

    /** Distance from the tracked point to the rendered front bumper on
     * the ground, including the legibility scale used in normal navigation. */
    fun bumperMetres(zoom: Double): Double? {
        val car = driver ?: return null
        if (!enabled || disposed || !selected || zoom < 15.0) return null
        val ppm = VehicleCamera.pixelsPerMetre(car.point.lat, zoom, dp)
        val size = VehicleCamera.sizes.getValue(id)
        val diameter = VehicleCamera.navigationDiameter(size, dp, zoom, ppm,
            usable() * .94, amount.toDouble())
        return .5 * diameter * VehicleCamera.NORMALIZED_RADIUS / ppm
    }

    /** Called with actual SDK-projected coordinates, also during a gesture
     * or SDK camera ease. A failed/late GL frame leaves the 2D pin visible. */
    fun place(pixel: PointF?, bearing: Double, tilt: Double, night: Boolean, zoom: Double = 0.0,
              heading: Double? = null, following: Boolean = false) {
        val car = driver
        if (!enabled || disposed || !selected || car == null || !host.isAttachedToWindow) {
            hideModel()
            return
        }
        val normal = 56f * dp
        val dimensions = VehicleCamera.sizes.getValue(id)
        val ppm = VehicleCamera.pixelsPerMetre(car.point.lat, zoom, dp)
        val diameter = VehicleCamera.navigationDiameter(dimensions, dp, zoom, ppm,
            usable() * .94, amount.toDouble()).toFloat()
        if (pixel == null || !pixel.x.isFinite() || !pixel.y.isFinite() ||
            host.width <= 0 || host.height <= 0 || pixel.x < -diameter || pixel.y < -diameter ||
            pixel.x > host.width + diameter || pixel.y > host.height + diameter) {
            // A pan can cross the edge repeatedly. Keep the texture and its
            // worker alive without issuing GL requests for an off-screen car.
            ground?.offscreen()
            model?.visibility = View.INVISIBLE
            return
        }
        val view = model ?: AvatarView(host.context, ground).also { view ->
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
        // A 36.87° vertical field of view puts the map camera 1.5 view
        // heights from the ground target. Use that lens for the vehicle and
        // project the tyre contact patch onto the driver's geographic point.
        val projected = diameter * VehicleCamera.NORMALIZED_RADIUS
        val perspective = (projected / (3f * host.height)).coerceIn(.01f, .20f)
        val pitch = Math.toRadians(tilt)
        val centre = dimensions.midHeight / dimensions.length
        val rise = projected * centre * sin(pitch) / (1 + 2 * centre * cos(pitch) * perspective)
        val anchor = max(amount, 1f - normal / diameter)
        // The map may reproject every vsync. Keep the screen position live
        // without bypassing the lower wheel cadence during GPS following.
        val distance = if (performanceMode) wheels.distance(time()) else sampledDistance
        view.pose(id, pixel.x, pixel.y - (rise * anchor).toFloat(), diameter, ((heading ?: car.rotation) - bearing).toFloat(),
            tilt.toFloat(), night, perspective, distance, vehicleLights, vehiclePaint, vehicleDoors, performanceMode)
        ground?.place(car.point, view.diameter, (rise * anchor).toFloat(), mode == Mode.CLOSE, following)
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
        // The projected map regains the area behind the badge on exit.
        // Keep the signal at its last dock until it eases back to its pin.
        val keepDock = closing && projected && dockSize > 0f
        val size = if (keepDock) dockSize else min(min(96f * dp, space * .35f), (space - 48f * dp) * .85f)
        if (size < 22f * dp) {
            signal?.visibility = View.INVISIBLE
            return false
        }
        val lamp = signal ?: FocusSignal(host.context).also {
            signal = it
            host.addView(it, FrameLayout.LayoutParams((54 * dp).roundToInt(), (96 * dp).roundToInt()))
        }
        val t = lampFraction.coerceAtMost(1f)
        if (!keepDock) {
            dockX = host.width - insetRight() - size * .43f
            dockY = insetTop() + size * .61f
            dockSize = size
        }
        val x = dockX
        val y = dockY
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
        wheels.sample(time(), 0.0)
        display.removeFrameCallback(tick)
        queued = false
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
        host.dragFocus = null
        host.dismissFocus = null
        manual = null
        returning = null
        host.removeOnAttachStateChangeListener(this)
        display.removeFrameCallback(tick)
        model?.onReady = null
        model?.dispose()
        model = null
        signal = null
        start = null
    }
}
