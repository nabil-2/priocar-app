package de.nabil.priocar

import android.os.Handler
import android.os.Looper
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.layers.PropertyFactory.textOpacity
import org.maplibre.android.style.sources.GeoJsonSource
import java.util.concurrent.Executors

/** Derived from the very same DEM snapshot as the mesh. No new tile source,
 * second download, or elevation work on the UI or render thread. */
internal class TerrainContours(private val map: MapLibreMap, style: Style) {
    private val labels = style.getLayerAs<SymbolLayer>("elevation-labels")
    private val summits = style.getLayerAs<SymbolLayer>("summits")
    private var lastAlpha = 1f
    private val source = style.getSourceAs<GeoJsonSource>(TerrainStyle.LINES)
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var closed = false
    private var precise = true
    private var pending = false
    private var dirty = false
    private var working = false
    private var previous: ContourWindow? = null
    private var revision = -1L
    private val changed = Runnable { update(precise) }
    private val refresh = Runnable {
        pending = false
        if (!closed && dirty) compute()
    }

    init { TerrainGrid.addListener(changed) }

    fun close() {
        closed = true
        TerrainGrid.removeListener(changed)
        main.removeCallbacks(refresh)
    }

    fun update(high: Boolean) {
        if (closed || source == null) return
        precise = high
        dirty = true
        if (pending || working) return
        pending = true
        main.postDelayed(refresh, if (precise) 110L else 300L)
    }

    private fun compute() {
        dirty = false
        val camera = map.cameraPosition
        val target = camera.target ?: return
        // At steep pitch the final surface pass can foreshorten a whole
        // word into a few pixels. Preserve contours and fade only their text.
        val alpha = ((46 - camera.tilt) / 18).toFloat().coerceIn(0f, 1f)
        if (alpha != lastAlpha) {
            labels?.setProperties(textOpacity(.70f * alpha))
            summits?.setProperties(textOpacity(alpha))
            lastAlpha = alpha
        }
        val bounds = map.projection.visibleRegion.latLngBounds
        val frame = ContourWindow.around(camera.zoom, target.latitude, bounds.longitudeWest,
            bounds.latitudeNorth, bounds.longitudeEast, bounds.latitudeSouth, precise)
        val rev = TerrainGrid.revision
        if (frame == previous && revision == rev) return
        if (frame == null || rev == 0L) {
            if (previous != null) source?.setGeoJson(EMPTY)
            previous = null
            return
        }
        working = true
        worker.execute {
            if (closed) return@execute
            val data = frame.draw(TerrainGrid.sampler()) { closed }
            main.post {
                if (closed) return@post
                working = false
                if (data != null) {
                    source?.setGeoJson(data)
                    previous = frame
                    revision = rev
                }
                if (dirty) update(precise)
            }
        }
    }

    companion object {
        const val EMPTY = """{"type":"FeatureCollection","features":[]}"""
        private val worker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "PrioCar contours").apply { isDaemon = true }
        }
    }
}
