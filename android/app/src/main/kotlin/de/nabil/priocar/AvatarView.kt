package de.nabil.priocar

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.SurfaceTexture
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.TextureView
import android.view.View
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.min
import kotlin.math.roundToInt

/** A measured, all-off mask (bit 16 alone) suppresses the night preview. */
internal data class LampPowers(val left: Float, val right: Float, val brake: Float, val dipped: Float) {
    companion object {
        val OFF = LampPowers(0f,0f,0f,0f)

        fun resolve(mask: Int, night: Boolean): LampPowers {
            val bits = if (night && mask and 16 == 0) mask or 8 else mask
            fun lamp(bit: Int) = if (bits and bit != 0) 1f else 0f
            return LampPowers(lamp(1), lamp(2), lamp(4), lamp(8))
        }
    }

    fun toward(target: LampPowers, elapsed: Long): LampPowers {
        fun ramp(from: Float, to: Float, duration: Long): Float {
            if (from == to || elapsed >= duration) return to
            val t = elapsed.toFloat() / duration
            return from + (to - from) * t * t * (3f - 2f*t)
        }
        return LampPowers(ramp(left,target.left,115), ramp(right,target.right,115),
            ramp(brake,target.brake,145), ramp(dipped,target.dipped,235))
    }
}

internal data class AvatarPose(
    val id: String, val yaw: Float, val tilt: Float, val night: Boolean, val pixels: Int,
    val selection: Long, val perspective: Float, val distance: Float, val vehicleLights: Int = 0,
    val extent: Float = 1f, val powers: LampPowers = LampPowers.resolve(vehicleLights, night),
    val vehiclePaint: Int = 0, val doors: DoorPose = DoorPose.SHUT,
    val wiperPhase: Float = 0f
)

/**
 * The SDK supplies the ground point and camera. MapLibre composites the
 * vehicle in its depth pass. Other hosts display the same poses in this
 * view. GPS updates never wait for decompression or GPU work.
 * No GL thread, buffers or surface are needed for the default arrow.
 */
internal class AvatarView(context: Context, private val ground: VehicleLayer? = null) : TextureView(context), TextureView.SurfaceTextureListener {
    var onReady: ((Boolean) -> Unit)? = null
    private var worker: AvatarWorker? = null
    private var closing: SurfaceTexture? = null
    private var current: AvatarPose? = null
    private var selection = 0L
    private var ready = false
    private var presented = 0L
    private var requestedAt = 0L
    private var refresh: AvatarPose? = null
    private var disposed = false
    private var failed: String? = null
    private var centerX = 0f
    private var centerY = 0f
    private var size = 0f
    val diameter get() = size

    private val wipers = WiperMotion()
    private var weather: RoadWeather? = null
    private var wiperDiameter = 0f
    private var fullRate = true
    private var manualTime: Long? = null
    private val sweep = Runnable {
        val pose = current ?: return@Runnable
        if (!ready || visibility != VISIBLE) return@Runnable
        val phase = sampleWipers()
        if (phase != pose.wiperPhase) {
            val next = pose.copy(wiperPhase = phase)
            current = next
            requestFrame(next)
        }
    }

    private fun sampleWipers(): Float {
        removeCallbacks(sweep)
        val time = manualTime
        val level = ThermalProbe.level
        wipers.advance(weather, System.currentTimeMillis(), time ?: SystemClock.uptimeMillis(),
            wiperDiameter, time != null || ready && level < 2 && ValueAnimator.areAnimatorsEnabled(),
            fullRate && level == 0)
        if (time == null) wipers.delayMillis?.let { postOnAnimationDelayed(sweep, it) }
        return wipers.phase
    }

    private fun stopWipers() {
        removeCallbacks(sweep)
        wipers.reset()
    }

    fun offscreen() {
        if (visibility != VISIBLE) return
        stopWipers()
        weather = null
        visibility = INVISIBLE
    }

    // Real indicator pulses are supplied by the car. Smooth only the edges.
    // These few updates also run when stopped, without a perpetual frame loop.
    private var doorsFrom = DoorPose.SHUT
    private var doorsTarget = DoorPose.SHUT
    private var doorsStarted = 0L
    private val swing = object : Runnable {
        override fun run() {
            val pose = current ?: return
            val doors = doorsFrom.toward(doorsTarget, SystemClock.uptimeMillis() - doorsStarted)
            if (pose.doors != doors) {
                val next = pose.copy(doors = doors)
                current = next
                requestFrame(next)
            }
            if (doors != doorsTarget) postOnAnimation(this)
        }
    }
    private var from = LampPowers.OFF
    private var target = LampPowers.OFF
    private var started = 0L
    private val fade = object : Runnable {
        override fun run() {
            val pose = current ?: return
            val powers = from.toward(target, SystemClock.uptimeMillis() - started)
            if (pose.powers != powers) {
                val next = pose.copy(powers = powers)
                current = next
                requestFrame(next)
            }
            if (powers != target) postOnAnimation(this)
        }
    }

    init {
        isOpaque = false
        visibility = View.INVISIBLE
        alpha = 0f
        surfaceTextureListener = this
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val n = min(1024, min(MeasureSpec.getSize(widthMeasureSpec), MeasureSpec.getSize(heightMeasureSpec)))
        setMeasuredDimension(n,n)
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed,l,t,r,b)
        locate()
    }

    private fun locate() {
        if (width == 0 || size <= 0f) return
        translationX = centerX - width / 2f - left
        translationY = centerY - height / 2f - top
        scaleX = size / width
        scaleY = scaleX
    }

    fun pose(id: String, x: Float, y: Float, diameter: Float, yaw: Float, tilt: Float, night: Boolean,
             perspective: Float = .105f, distance: Float = 0f, vehicleLights: Int = 0,
             vehiclePaint: Int = 0, vehicleDoors: Int = 0, performanceMode: Boolean = true,
             weather: RoadWeather? = null, frameTimeMillis: Long? = null) {
        if (disposed || failed == id) return
        if (!x.isFinite() || !y.isFinite() || !yaw.isFinite() || !tilt.isFinite() ||
            !diameter.isFinite() || diameter <= 0f || id !in AvatarMesh.models) {
            hide()
            return
        }
        failed = null
        centerX = x
        centerY = y
        // Preserve the model's physical scale. During normal navigation
        // reserve space for the projected beams, while a close-up needs
        // only a narrow margin beyond the screen edges.
        val extent = if (night) (1250f / diameter).coerceIn(1.75f, 3.8f) else 1f
        size = diameter * extent
        locate()
        val resolution = AvatarRaster.pixels(size, night, performanceMode)
        // Avoid redrawing for the last fractions of a degree while following a straight road.
        // The worker can skip a superseded request. Even A → B → A must
        // signal readiness again if B never made it to the display.
        val changed = current?.id != id
        if (changed) {
            selection++
            visibleModel(false)
            stopWipers()
        }
        // Keep a pending wake-up through repeated map projections. Include
        // the actual car diameter here, never the extended headlight area.
        val resample = changed || this.weather != weather || fullRate != performanceMode ||
            (diameter < WiperMotion.MIN_DIAMETER) != (wiperDiameter < WiperMotion.MIN_DIAMETER) ||
            manualTime != frameTimeMillis
        this.weather = weather
        wiperDiameter = diameter
        fullRate = performanceMode
        manualTime = frameTimeMillis
        val phase = if (resample) sampleWipers() else wipers.phase
        var next = AvatarPose(id, (yaw * 10).roundToInt() / 10f,
            (tilt * 10).roundToInt() / 10f, night, resolution, selection,
            (perspective * 2000).roundToInt() / 2000f, distance, vehicleLights, extent,
            vehiclePaint = vehiclePaint, wiperPhase = phase)
        val previous = current
        val desired = DoorPose.from(id, vehicleDoors)
        if (previous == null || previous.id != id || desired != doorsTarget) {
            removeCallbacks(swing)
            doorsTarget = desired
            if (previous?.id == id && previous.doors != desired && ready && ValueAnimator.areAnimatorsEnabled()) {
                doorsFrom = previous.doors
                doorsStarted = SystemClock.uptimeMillis()
                next = next.copy(doors = doorsFrom)
                postOnAnimation(swing)
            } else next = next.copy(doors = desired)
        } else next = next.copy(doors = previous.doors)
        if (previous == null || previous.id != id || previous.night != night) {
            removeCallbacks(fade)
            target = next.powers
        } else {
            if (next.powers != target) {
                removeCallbacks(fade)
                target = next.powers
                if (ready && ValueAnimator.areAnimatorsEnabled() && previous.powers != target) {
                    from = previous.powers
                    started = SystemClock.uptimeMillis()
                    postOnAnimation(fade)
                    next = next.copy(powers = from)
                }
            } else if (previous.powers != target) {
                next = next.copy(powers = previous.powers)
            }
        }
        if (current == next) return
        if (ground == null && (previous?.pixels != next.pixels || previous.selection != next.selection)) {
            requestedAt = presented
            refresh = null
        }
        current = next
        visibility = VISIBLE
        if (ground == null && worker == null) surfaceTexture?.let { connect(it) }
        requestFrame(next)
    }

    fun roll(distance: Float) {
        val pose = current ?: return
        if (pose.distance == distance || visibility != VISIBLE) return
        val next = pose.copy(distance = distance)
        current = next
        requestFrame(next)
    }

    private fun requestFrame(pose: AvatarPose) {
        if (ground == null) worker?.request(pose)
        else ground.request(pose, ::visibleModel, ::renderFailed)
    }

    internal fun renderFailed(id: String) {
        if (current?.id != id) return
        failed = id
        hide()
    }

    private fun visibleModel(show: Boolean) {
        if (ready == show) return
        ready = show
        // Only the standalone renderer uses the view itself.
        alpha = if (show && ground == null) 1f else 0f
        if (!show) stopWipers()
        else if (manualTime == null && weather != null) sweep.run()
        onReady?.invoke(show)
    }

    fun hide() {
        if (current == null && worker == null) return
        removeCallbacks(swing)
        removeCallbacks(fade)
        stopWipers()
        weather = null
        current = null
        refresh = null
        visibleModel(false)
        visibility = INVISIBLE
        ground?.hide()
        // Never allow two EGL producers to contend for the same texture.
        val old = worker ?: return
        worker = null
        val surface = surfaceTexture
        closing = surface
        old.stop {
            if (closing === surface) {
                closing = null
                if (surface != null && isAvailable && surfaceTexture === surface) connect(surface)
            } else {
                surface?.release()
            }
        }
    }

    fun dispose() {
        disposed = true
        onReady = null
        hide()
    }

    private fun connect(texture: SurfaceTexture) {
        if (ground != null || worker != null || disposed || closing === texture) return
        val pose = current ?: return
        val next = AvatarWorker(context.applicationContext, texture) { sender, rendered, ok ->
            if (worker === sender && current?.selection == rendered.selection) {
                if (ok) {
                    visibleModel(true)
                    // eglSwapBuffers and onSurfaceTextureUpdated can arrive
                    // in either order. A timer or a vsync alone does not mean
                    // that Android latched the first buffer at the new size.
                    if (current?.pixels == rendered.pixels) {
                        refresh = rendered
                        redrawAfterLatch()
                    }
                } else {
                    renderFailed(rendered.id)
                }
            }
        }
        worker = next
        requestedAt = presented
        refresh = null
        next.request(pose)
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) = connect(texture)

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) {
        current?.let { worker?.request(it) }
    }

    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        if (ground != null) return true
        val owner = worker
        refresh = null
        worker = null
        visibleModel(false)
        if (closing === texture) {
            closing = null
            return false // the in-flight stop callback owns this texture
        }
        if (owner == null) return true
        owner.stop { texture.release() }
        return false
    }

    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) {
        if (texture !== surfaceTexture || ground != null) return
        presented++
        redrawAfterLatch()
    }

    private fun redrawAfterLatch() {
        val frame = refresh ?: return
        if (presented <= requestedAt) return
        refresh = null
        val source = worker ?: return
        val generation = requestedAt
        // The listener may be running inside TextureView.draw(). Posting
        // another buffer during that traversal can coalesce the invalidation.
        // Submit on the following animation tick, using the newest pose.
        postOnAnimation {
            val latest = current ?: return@postOnAnimation
            if (source === worker && generation == requestedAt &&
                frame.selection == latest.selection && frame.pixels == latest.pixels) {
                source.request(latest)
            }
        }
    }
}

/** One pending pose maximum, even on a slow GPU. EGL is owned by this thread. */
internal class AvatarWorker(
    private val context: Context,
    private val texture: SurfaceTexture,
    private val complete: (AvatarWorker, AvatarPose, Boolean) -> Unit
) {
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("PrioCar vehicle").apply { start() }
    private val handler = Handler(thread.looper)
    private val pending = AtomicReference<AvatarPose?>()
    private var gl: AvatarRenderer? = null
    private var drawn: Long? = null
    private var drawnPixels = 0

    fun request(pose: AvatarPose) {
        if (pending.getAndSet(pose) == null) handler.post { draw() }
    }

    private fun draw() {
        val pose = pending.getAndSet(null) ?: return
        try {
            val renderer = gl ?: AvatarRenderer(context.assets, texture).also { gl = it }
            renderer.draw(pose)
            // EGL may draw the first new pose into the old buffer. On a
            // static Android Auto stop there is no next animation frame to
            // fix it. Reuse the post-composition redraw for each resize.
            if (drawn != pose.selection || drawnPixels != pose.pixels) {
                drawn = pose.selection
                drawnPixels = pose.pixels
                main.post { complete(this, pose, true) }
            }
        } catch (e: Exception) {
            Log.w("PrioCar", "Vehicle rendering unavailable", e)
            main.post { complete(this, pose, false) }
        }
    }

    fun stop(done: () -> Unit) {
        pending.set(null)
        handler.post {
            try {
                gl?.close()
            } finally {
                main.post { done() }
                thread.quitSafely()
            }
        }
    }
}
