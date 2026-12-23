package de.nabil.priocar

import android.graphics.PointF
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import androidx.annotation.Keep
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CustomLayer

/**
 * Warp the final map image with a last MapLibre OpenGL layer. The GL backend
 * binds the view's own SurfaceTexture, so a second EGL producer on that view
 * would contend with MapLibre. No CPU readback or surface switch is needed.
 */
@Keep
internal class TerrainSurface(private val view: View, private val reposition: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private external fun create(): Long
    private data class Frame(val pose: TerrainMesh.Pose, val width: Int, val height: Int)
    private var enabled = false
    private var road: MapLibreMap? = null
    private var high = true
    private val heightsChanged = Runnable { road?.let { update(it, high) } }
    @Volatile private var requested: Frame? = null
    @Volatile private var shown: TerrainMesh? = null

    val ready get() = requested != null && shown != null

    fun install(style: Style) {
        val host = try {
            System.loadLibrary("priocar_city")
            create()
        } catch (error: LinkageError) {
            Log.w("PrioTerrain", "Keeping shaded relief", error)
            0L
        }
        if (host != 0L) style.addLayer(CustomLayer("terrain-surface", host))
        else enable(false)
    }

    fun enable(value: Boolean) {
        if (value == enabled) return
        enabled = value
        if (value) {
            TerrainGrid.addListener(heightsChanged)
        } else {
            TerrainGrid.removeListener(heightsChanged)
            requested = null
            shown = null
            road?.triggerRepaint()
            road = null
        }
    }

    fun update(map: MapLibreMap, precise: Boolean) {
        if (!enabled) return
        road = map
        high = precise
        val w = view.width
        val h = view.height
        val position = map.cameraPosition
        val target = position.target ?: return
        val revision = TerrainGrid.revision
        val next = if (position.tilt > 0 && w > 0 && h > 0 && revision > 0) {
            val projection = map.projection
            val center = projection.toScreenLocation(target)
            // The GL mesh and Android overlays use physical pixels. Measure
            // across the target row, where pitch causes no foreshortening.
            // This also accounts for density changes on projected displays.
            val beside = projection.fromScreenLocation(PointF(center.x + 32f, center.y))
            val mpp = (target.distanceTo(beside) / 32).takeIf { it.isFinite() && it > 0 }
                ?: projection.getMetersPerPixelAtLatitude(target.latitude)
            Frame(TerrainMesh.Pose(target.latitude, target.longitude,
                center.x.toDouble(), center.y.toDouble(), mpp, position.tilt, position.bearing,
                precise, revision), w, h)
        } else null
        if (next == requested) return
        requested = next
        if (next == null) shown = null
        // New elevations from disk may arrive after the final camera callback.
        map.triggerRepaint()
    }

    /** Called on the GL thread. Skip superseded poses and reuse immutable geometry. */
    fun mesh(): TerrainMesh? {
        val frame = requested ?: return null
        val old = shown
        if (old != null && frame.pose == old.pose && frame.width == old.width &&
            frame.height == old.height) return old
        val mesh = TerrainMesh(frame.pose, frame.width, frame.height)
        if (requested !== frame) return shown
        shown = mesh
        // MapLibre's camera-idle event can predate the final DEM tile. The
        // signal and driver are separate Android views above the GL surface.
        // Reproject them once when this exact mesh replaces the old one.
        main.post {
            if (requested === frame && shown === mesh && enabled) reposition()
        }
        return mesh
    }

    fun project(p: PointF) = if (ready) shown?.project(p) ?: p else p
    fun original(p: PointF) = if (ready) shown?.original(p) ?: p else p

    fun panTarget(focus: PointF, dx: Float, dy: Float): PointF {
        val mesh = if (ready) shown else null
        return mesh?.panTarget(focus, dx, dy) ?: PointF(focus.x + dx, focus.y + dy)
    }
}
