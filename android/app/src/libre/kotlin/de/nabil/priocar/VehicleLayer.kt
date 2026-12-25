package de.nabil.priocar

import android.graphics.SurfaceTexture
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import androidx.annotation.Keep
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CustomLayer
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The vehicle renderer still owns its EGL context, meshes, shadows and
 * animations. MapLibre consumes that texture in the same frame and depth
 * buffer as the buildings. Only a geographic anchor crosses this boundary,
 * never the position of a previous frame on the Android UI thread.
 */
internal class VehicleLayer(private val host: View) {
    private val main = Handler(Looper.getMainLooper())
    private var worker: AvatarWorker? = null
    private var output: SurfaceTexture? = null
    private var closing: SurfaceTexture? = null
    @Volatile private var pose: AvatarPose? = null
    private var notify: ((Boolean) -> Unit)? = null
    private var onFailure: ((String) -> Unit)? = null
    @Volatile private var pass: Pass? = null
    @Volatile private var location: Anchor? = null
    @Volatile var observed: (() -> Unit)? = null
    private data class Anchor(val point: RoadPoint, val width: Double, val height: Double,
                              val lift: Double, val focus: Boolean, val following: Boolean)

    fun install(style: Style, road: MapLibreMap) {
        remove()
        try {
            System.loadLibrary("priocar_city")
            val next = Pass(road)
            val handle = next.create()
            if (handle != 0L) {
                pass = next
                style.addLayer(CustomLayer("driver-model", handle))
            }
        } catch (error: LinkageError) {
            Log.w("PrioCar", "Keeping the position marker", error)
        }
    }

    fun place(point: RoadPoint, diameter: Float, lift: Float, focus: Boolean, following: Boolean) {
        if (host.width <= 0 || host.height <= 0) return
        val next = Anchor(point, diameter.toDouble() / host.width, diameter.toDouble() / host.height,
            2.0 * lift / host.height, focus, following)
        if (location == next) return
        location = next
        pass?.road?.triggerRepaint()
    }

    fun request(next: AvatarPose, ready: (Boolean) -> Unit, failed: (String) -> Unit) {
        val changed = next.selection != pose?.selection
        pose = next
        notify = ready
        onFailure = failed
        if (changed) pass?.show = false
        if (worker == null) {
            output?.let(::connect) ?: pass?.road?.triggerRepaint()
        }
        worker?.request(next)
    }

    private fun connect(texture: SurfaceTexture) {
        if (output !== texture) {
            releaseOutput()
            output = texture
        }
        val model = pose ?: return
        if (worker != null || closing === texture) return
        worker = AvatarWorker(host.context.applicationContext, texture) { sender, rendered, ok ->
            if (worker === sender && pose?.selection == rendered.selection) {
                if (ok) {
                    // A change of raster size takes effect at the next dequeue.
                    host.postOnAnimation {
                        if (worker === sender) pose?.let(sender::request)
                    }
                } else {
                    // The view owns the selection and its animation callbacks.
                    // Stop them too, so another wheel tick cannot restart EGL.
                    onFailure?.invoke(rendered.id)
                }
            }
        }.also { it.request(model) }
    }

    private fun stopWorker() {
        val old = worker ?: return
        val surface = output ?: return
        worker = null
        closing = surface
        old.stop {
            // A pause/resume can arrive before EGL releases its producer.
            // Reuse the consumer only when the old connection is gone.
            if (closing === surface) {
                closing = null
                if (surface === output && pose != null) connect(surface)
            } else {
                surface.release()
            }
        }
    }

    private fun releaseOutput() {
        val surface = output ?: return
        stopWorker()
        output = null
        surface.setOnFrameAvailableListener(null)
        if (closing === surface) closing = null else surface.release()
    }

    fun offscreen() {
        if (location == null) return
        location = null
        pass?.road?.triggerRepaint()
    }

    fun hide() {
        offscreen()
        pose = null
        onFailure = null
        notify = null
        pass?.show = false
        stopWorker()
    }

    fun remove() {
        pass = null
        releaseOutput()
        notify?.invoke(false)
    }

    /** One consumer per style. Recreate it after loss of the map GL context. */
    @Keep
    private inner class Pass(val road: MapLibreMap) {
        external fun create(): Long
        private val waiting = AtomicBoolean()
        private val transform = FloatArray(16)
        private val values = DoubleArray(11)
        private var texture: SurfaceTexture? = null
        @Volatile var show = false

        @Suppress("unused")
        private fun wanted() = pass === this && location != null

        @Suppress("unused")
        private fun unavailable() {
            show = false
            main.post {
                if (pass === this) {
                    releaseOutput()
                    notify?.invoke(false)
                }
            }
        }

        @Suppress("unused")
        private fun latch(name: Int, first: Boolean): DoubleArray? {
            if (pass !== this) return null
            if (first) texture = null
            val target = location
            val input = texture
            if (input == null) {
                if (target == null) return null
                val next = SurfaceTexture(name)
                texture = next
                waiting.set(false)
                show = false
                next.setOnFrameAvailableListener({ source ->
                    if (pass === this && output === source) {
                        waiting.set(true)
                        road.triggerRepaint()
                    }
                }, main)
                main.post { if (pass === this) connect(next) else next.release() }
                return null
            }
            if (waiting.getAndSet(false)) {
                input.updateTexImage()
                input.getTransformMatrix(transform)
                observed?.invoke()
                // A stationary pose might finish while panned offscreen.
                // Keep it ready for the return even if no GPS fix follows.
                if (!show && pose != null) {
                    show = true
                    main.post {
                        if (pass === this && output === input && show && pose != null) notify?.invoke(true)
                    }
                }
            }
            if (!show || target == null) return null
            values[0] = target.point.lat
            values[1] = target.point.lon
            values[2] = target.width
            values[3] = target.height
            values[4] = target.lift
            values[5] = if (target.focus) 1.0 else 0.0
            values[6] = if (target.following) 1.0 else 0.0
            // The producer has no rotation. Keep the actual crop and Y flip
            // supplied by the BufferQueue, including during a resize.
            values[7] = transform[0].toDouble()
            values[8] = transform[5].toDouble()
            values[9] = transform[12].toDouble()
            values[10] = transform[13].toDouble()
            return values
        }
    }
}
