package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.opengl.GLUtils
import android.opengl.GLES20
import android.util.Log
import android.view.View
import androidx.annotation.Keep
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CustomLayer
import org.maplibre.android.style.layers.PropertyFactory.visibility
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Load a single local mosaic on demand. A driving view never decodes one. */
@Keep
internal class EarthLayer(private val view: View, private val road: MapLibreMap,
                          private val night: Boolean, private val changed: () -> Unit) {
    private external fun create(night: Boolean): Long
    private val pending = AtomicReference<Bitmap?>()
    private val reading = AtomicBoolean()
    @Volatile private var closed = false
    private var layer: CustomLayer? = null
    private var enabled = true
    @Volatile private var projected = false
    val ready get() = enabled && projected && !closed

    // Route strokes and destination pins must stay in the same projection.
    // Keep an overview on the flat map even for transcontinental trips.
    fun update(frame: RoadFrame) {
        val next = frame.route.isEmpty() && frame.alternatives.isEmpty() && frame.pins.none { it.routePlace }
        if (enabled == next) return
        enabled = next
        layer?.setProperties(visibility(if (enabled) "visible" else "none"))
        view.post { if (!closed) changed() }
    }

    /** Called only when the GPU enters or leaves the spherical projection. */
    @Suppress("unused")
    private fun projection(active: Boolean) {
        projected = active
        view.post { if (!closed) changed() }
    }

    fun install(style: Style) {
        try {
            System.loadLibrary("priocar_city")
            val handle = create(night)
            if (handle != 0L) layer = CustomLayer("earth", handle).also { style.addLayer(it) }
        } catch (error: LinkageError) {
            Log.w("PrioEarth", "Keeping the vector world map", error)
        }
    }

    /** Called with an empty 2D texture bound on the actual map renderer. */
    @Suppress("unused")
    private fun upload(): Boolean {
        if (closed) return false
        val image = pending.getAndSet(null)
        if (image != null) {
            try {
                GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, image, 0)
                return true
            } finally {
                image.recycle()
                reading.set(false)
            }
        }
        if (!reading.compareAndSet(false, true)) return false
        val limit = IntArray(1)
        GLES20.glGetIntegerv(GLES20.GL_MAX_TEXTURE_SIZE, limit, 0)
        val detailed = night && limit[0] >= 3600
        worker.execute {
            if (closed) return@execute
            val bitmap = runCatching {
                val options = BitmapFactory.Options().apply {
                    // Resolving smaller towns needs the original 0.1° sampling.
                    // An opaque RGB565 texture holds that at about 12 MiB.
                    // Fall back to 1800x900 on a 2048px GPU.
                    inSampleSize = if (detailed) 1 else if (night) 2 else 4
                    inScaled = false
                    inPreferredConfig = if (detailed) Bitmap.Config.RGB_565 else Bitmap.Config.ARGB_8888
                }
                val path = if (night) "earth/night.jpg" else "earth/day.jpg"
                view.context.assets.open(path).use { BitmapFactory.decodeStream(it, null, options) }
            }.getOrNull()
            if (bitmap == null) {
                Log.w("PrioEarth", "Earth texture unavailable")
                return@execute
            }
            pending.set(bitmap)
            if (closed) pending.getAndSet(null)?.recycle()
            else view.post { if (!closed) road.triggerRepaint() }
        }
        return false
    }

    fun close() {
        closed = true
        layer = null
        pending.getAndSet(null)?.recycle()
    }

    companion object {
        private val worker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "PrioCar globe").apply { isDaemon = true }
        }
    }
}
