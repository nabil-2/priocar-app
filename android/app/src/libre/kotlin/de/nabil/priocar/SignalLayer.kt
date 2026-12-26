package de.nabil.priocar

import android.graphics.Bitmap
import android.util.Log
import android.view.View
import androidx.annotation.Keep
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CustomLayer
import java.nio.ByteBuffer

/** The normal lamp lives in the map render pass. The separate signal in
 * vehicle inspection is deliberately docked to the edge of the display. */
internal class SignalLayer(
    private val host: View,
    private val icons: RoadIcons,
    private val fallback: () -> Unit
) {
    // The GL thread takes one local reference to this immutable pair. A
    // phase change cannot mix the old lamp with another intersection.
    @Keep
    private class Sprite(@JvmField val placement: DoubleArray, @JvmField val rgba: ByteBuffer)

    @Keep
    private inner class Pass(val map: MapLibreMap) {
        @Volatile @JvmField var sprite: Sprite? = null
        external fun create(spriteType: Class<*>): Long

        @Suppress("unused")
        private fun unavailable() {
            host.post {
                if (pass === this) {
                    remove()
                    fallback()
                }
            }
        }
    }

    private var pass: Pass? = null
    private var previous: RoadPin? = null
    private var width = 0
    private var height = 0
    private var revision = 0

    fun install(style: Style, map: MapLibreMap) {
        remove()
        try {
            System.loadLibrary("priocar_city")
            val layer = Pass(map)
            val handle = layer.create(Sprite::class.java)
            if (handle != 0L) {
                style.addLayer(CustomLayer("live-signal", handle))
                pass = layer
            }
        } catch (error: LinkageError) {
            Log.w("PrioCar", "Using the signal view", error)
        }
    }

    fun remove() {
        pass?.sprite = null
        pass = null
        previous = null
    }

    /** Returns true when the native layer owns the lamp for this frame. */
    fun place(pin: RoadPin?): Boolean {
        val layer = pass ?: return false
        if (pin == null || host.width < 1 || host.height < 1) {
            if (layer.sprite != null) {
                layer.sprite = null
                previous = null
                layer.map.triggerRepaint()
            }
            return pin == null
        }
        if (previous == pin && width == host.width && height == host.height) return true
        val image = icons.get(pin.icon)
        check(image.config == Bitmap.Config.ARGB_8888)
        val same = if (pin.icon == previous?.icon) layer.sprite?.rgba else null
        val pixels = same ?: ByteBuffer.allocateDirect(image.byteCount).also {
            image.copyPixelsToBuffer(it)
            it.rewind()
            revision++
        }
        width = host.width
        height = host.height
        previous = pin
        layer.sprite = Sprite(doubleArrayOf(
            pin.point.lat, pin.point.lon,
            image.width.toDouble() / width, image.height.toDouble() / height,
            image.width.toDouble(), image.height.toDouble(), image.rowBytes.toDouble(),
            revision.toDouble()
        ), pixels)
        layer.map.triggerRepaint()
        return true
    }
}
