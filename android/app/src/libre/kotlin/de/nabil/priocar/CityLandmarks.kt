package de.nabil.priocar

import android.animation.ValueAnimator
import android.content.res.AssetManager
import android.util.Log
import android.view.Choreographer
import android.view.View
import androidx.annotation.Keep
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.CustomLayer
import org.maplibre.android.style.layers.FillExtrusionLayer

/** Shared by phone, radio and projected views. No additional tile requests. */
@Keep
internal object CityLandmarks {
    const val REGION_BUILDINGS = 250_000
    const val ID = "hamburg-landmarks"
    private external fun create(assets: AssetManager, night: Boolean, callback: Runnable, extended: Boolean): Long
    private external fun hasTour(assets: AssetManager): Boolean
    private external fun hasDistricts(assets: AssetManager): Boolean
    @Volatile private var ids: Set<Long> = emptySet()
    private var checked = false
    private var districts: DistrictCoverage? = null

    // The mask and renderer are one layer. If either resource is missing,
    // keep the standard extrusions and the original landmark tour.
    @Synchronized
    fun coverage(assets: AssetManager): DistrictCoverage? {
        if (BuildConfig.PRIOCAR_LITE) return null
        if (!checked) {
            districts = runCatching {
                System.loadLibrary("priocar_city")
                if (hasTour(assets) && hasDistricts(assets)) DistrictCoverage.open(assets) else null
            }.onFailure { Log.w("PrioCity", "Keeping standard district blocks", it) }.getOrNull()
            checked = true
        }
        return districts
    }

    fun replaces(id: String?) = id?.toLongOrNull() in ids

    // Parse integer IDs directly in native style JSON. Passing large numeric IDs
    // through Android's Expression literals can round them to 32-bit floats.
    fun prepare(base: String, assets: AssetManager): String = runCatching {
        System.loadLibrary("priocar_city")
        check(hasTour(assets)) { "Missing or unreadable Hamburg tour" }
        val replaced = ids.ifEmpty {
            assets.open("landmarks/replaced.txt").bufferedReader().useLines { lines ->
                lines.map { it.toLong() }.toSet()
            }
        }
        check(replaced.isNotEmpty())
        val filter = """["!has","hide_3d"]"""
        val exclude = """["!in","${'$'}id",${replaced.joinToString(",")}]"""
        ids = replaced
        val cache = if (coverage(assets) != null) OfflineTiles.LANDMARK_CACHE else OfflineTiles.TOUR_CACHE
        // Older MapLibre caches still contain the combined extrusions.
        // Keep versioning internal to the app (stripped by OfflineTiles).
        base.replace("https://tiles.openfreemap.org/planet",
            "https://tiles.openfreemap.org/planet?$cache")
            .replace(filter, """["all",$filter,$exclude]""")
    }.getOrElse {
        Log.w("PrioCity", "Keeping standard buildings", it)
        base
    }

    fun install(style: Style, surface: View, road: MapLibreMap, night: Boolean): FlagFrames? {
        if (ids.isEmpty()) return null
        val frames = FlagFrames(surface, road)
        val assets = surface.context.assets
        val host = create(assets, night, frames, coverage(assets) != null)
        if (host == 0L) {
            // This style can already have received tiles with hide_3d on
            // covered polygons. Keep them visible if no renderer owns them.
            style.getLayerAs<FillExtrusionLayer>("buildings")?.setFilter(Expression.literal(true))
            Log.w("PrioCity", "Keeping standard buildings on this map")
            return null
        }
        // Map annotations are distinct from the names painted along streets.
        val anchor = if (style.getLayer("elevation-labels") != null) "elevation-labels" else "route-border"
        style.addLayerBelow(CustomLayer(ID, host), anchor)
        return frames
    }
}

/** A visible flag or a pending detail upload can request another map frame. The GL thread holds
 * a weak reference to this callback, scoped to one map and style. */
internal class FlagFrames(private val surface: View, private val road: MapLibreMap) :
    Runnable, Choreographer.FrameCallback {
    // Publish immutable snapshots. The renderer reads the same array once
    // for the tour and district passes, through its existing weak reference.
    @Keep @JvmField @Volatile var daylight: FloatArray? = null

    // Capture the UI thread's clock here, never in the GL callback.
    private val clock = Choreographer.getInstance()
    private var active = false
    private var closed = false
    private var posted = false
    private var upload = false
    private var drawnAt = 0L
    private var requestedAt = 0L
    private var interval = 0L

    @Synchronized
    fun update(enabled: Boolean, performanceMode: Boolean) {
        if (closed) return
        // Every vsync in performance mode, every other at 60 Hz in low mode.
        interval = if (performanceMode) 0L else 30_000_000L
        if (active == enabled) return
        active = enabled
        if (!enabled) cancel() else if (drawnAt != 0L) schedule()
    }

    // JNI calls run() after drawing the cloth. Never touch a View or the
    // MapLibre map here. Choreographer accepts posts from other threads.
    @Keep
    @Synchronized
    override fun run() {
        if (closed) return
        drawnAt = System.nanoTime()
        if (active) schedule()
    }

    // Finishing visible building data must also work with reduced motion.
    @Keep
    @Synchronized
    fun requestTiles() {
        if (closed) return
        upload = true
        drawnAt = System.nanoTime()
        if (active) schedule()
    }

    private fun schedule() {
        if (posted) return
        posted = true
        clock.postFrameCallback(this)
    }

    override fun doFrame(frameTimeNanos: Long) {
        synchronized(this) {
            if (!active || !posted) return
            posted = false
            if (!surface.isShown || surface.windowVisibility != View.VISIBLE ||
                (!upload && !ValueAnimator.areAnimatorsEnabled())) {
                upload = false
                drawnAt = 0L
                return
            }
            // Camera motion and incoming tiles can already have painted
            // this vsync. Keep one pending request until the map is idle.
            if (drawnAt >= frameTimeNanos || frameTimeNanos - requestedAt < interval) {
                schedule()
                return
            }
            drawnAt = 0L
            upload = false
            requestedAt = frameTimeNanos
        }
        road.triggerRepaint()
    }

    private fun cancel() {
        if (posted) clock.removeFrameCallback(this)
        posted = false
    }

    @Synchronized
    fun close() {
        closed = true
        daylight = null
        active = false
        cancel()
    }
}
