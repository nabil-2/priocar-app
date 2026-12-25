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
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Load a single local mosaic on demand. A driving view never decodes one. */
@Keep
internal class EarthLayer(private val view: View, private val road: MapLibreMap, private val night: Boolean) {
    private external fun create(night: Boolean): Long
    private val pending = AtomicReference<Bitmap?>()
    private val reading = AtomicBoolean()
    @Volatile private var closed = false

    fun install(style: Style) {
        try {
            System.loadLibrary("priocar_city")
            val layer = create(night)
            if (layer != 0L) style.addLayer(CustomLayer("earth", layer))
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
        if (reading.compareAndSet(false, true)) worker.execute {
            if (closed) return@execute
            val bitmap = runCatching {
                val options = BitmapFactory.Options().apply {
                    // 1800x900 or 1350x675. Both fit even a 2048px texture limit.
                    inSampleSize = if (night) 2 else 4
                    inScaled = false
                    inPreferredConfig = Bitmap.Config.ARGB_8888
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
        pending.getAndSet(null)?.recycle()
    }

    companion object {
        private val worker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "PrioCar globe").apply { isDaemon = true }
        }
    }
}
