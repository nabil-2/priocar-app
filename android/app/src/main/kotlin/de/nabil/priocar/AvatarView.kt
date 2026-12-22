package de.nabil.priocar

import android.content.Context
import android.graphics.SurfaceTexture
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Log
import android.view.TextureView
import android.view.View
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.min
import kotlin.math.roundToInt

internal data class AvatarPose(
    val id: String, val yaw: Float, val tilt: Float, val night: Boolean, val pixels: Int,
    val selection: Long, val perspective: Float, val distance: Float, val vehicleLights: Int = 0
)

/**
 * The SDK supplies the ground point and camera. Translation and scale happen
 * on the UI thread, so GPS updates never wait for decompression or GPU work.
 * No GL thread, buffers or surface are needed for the default arrow.
 */
internal class AvatarView(context: Context) : TextureView(context), TextureView.SurfaceTextureListener {
    var onReady: ((Boolean) -> Unit)? = null
    private var worker: AvatarWorker? = null
    private var closing: SurfaceTexture? = null
    private var current: AvatarPose? = null
    private var selection = 0L
    private var ready = false
    private var disposed = false
    private var failed: String? = null
    private var centerX = 0f
    private var centerY = 0f
    private var size = 0f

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
             perspective: Float = .105f, distance: Float = 0f, vehicleLights: Int = 0) {
        if (disposed || failed == id) return
        if (!x.isFinite() || !y.isFinite() || !yaw.isFinite() || !tilt.isFinite() ||
            !diameter.isFinite() || diameter <= 0f || id !in AvatarMesh.models) {
            hide()
            return
        }
        failed = null
        centerX = x
        centerY = y
        size = diameter
        locate()
        val resolution = when {
            diameter <= 200f -> 256
            diameter <= 415f -> 512
            else -> 1024
        }
        // Avoid redrawing for the last fractions of a degree while following a straight road.
        // The worker can skip a superseded request. Even A → B → A must
        // signal readiness again if B never made it to the display.
        if (current?.id != id) selection++
        val next = AvatarPose(id, (yaw * 10).roundToInt() / 10f,
            (tilt * 10).roundToInt() / 10f, night, resolution, selection,
            (perspective * 2000).roundToInt() / 2000f, distance, vehicleLights)
        if (current == next) return
        if (current?.id != id) visibleModel(false)
        current = next
        visibility = VISIBLE
        if (worker == null) surfaceTexture?.let { connect(it) }
        worker?.request(next)
    }

    fun roll(distance: Float) {
        val pose = current ?: return
        if (pose.distance == distance || visibility != VISIBLE) return
        val next = pose.copy(distance = distance)
        current = next
        worker?.request(next)
    }

    private fun visibleModel(show: Boolean) {
        if (ready == show) return
        ready = show
        alpha = if (show) 1f else 0f
        onReady?.invoke(show)
    }

    fun hide() {
        if (current == null && worker == null) return
        current = null
        visibleModel(false)
        visibility = INVISIBLE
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
        if (worker != null || disposed || closing === texture) return
        val pose = current ?: return
        val next = AvatarWorker(context.applicationContext, texture) { sender, rendered, ok ->
            if (worker === sender && current?.selection == rendered.selection) {
                if (ok) {
                    visibleModel(true)
                    // The first dequeue can precede the layout/buffer size change.
                    // Paint the latest pose once after composition, even without GPS movement.
                    postOnAnimation {
                        if (worker === sender && current?.selection == rendered.selection) {
                            current?.let(sender::request)
                        }
                    }
                } else {
                    failed = rendered.id
                    hide()
                }
            }
        }
        worker = next
        next.request(pose)
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) = connect(texture)

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) {
        current?.let { worker?.request(it) }
    }

    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        val owner = worker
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

    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit
}

/** One pending pose maximum, even on a slow GPU. EGL is owned by this thread. */
private class AvatarWorker(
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

    fun request(pose: AvatarPose) {
        if (pending.getAndSet(pose) == null) handler.post { draw() }
    }

    private fun draw() {
        val pose = pending.getAndSet(null) ?: return
        try {
            val renderer = gl ?: AvatarRenderer(context.assets, texture).also { gl = it }
            renderer.draw(pose)
            if (drawn != pose.selection) {
                drawn = pose.selection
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
