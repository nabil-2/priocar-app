package de.nabil.priocar

import android.animation.ValueAnimator
import android.content.res.AssetManager
import android.util.Log
import android.view.Choreographer
import android.view.View
import androidx.annotation.Keep
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CustomLayer

/** Shared by phone, radio and projected views. No additional tile requests. */
@Keep
internal object CityLandmarks {
    const val ID = "hamburg-landmarks"
    private external fun create(assets: AssetManager, night: Boolean, callback: Runnable): Long
    @Volatile private var ids: Set<Long> = emptySet()

    fun replaces(id: String?) = id?.toLongOrNull() in ids

    // Parse integer IDs directly in native style JSON. Passing large numeric IDs
    // through Android's Expression literals can round them to 32-bit floats.
    fun prepare(base: String, assets: AssetManager): String = runCatching {
        System.loadLibrary("priocar_city")
        val replaced = ids.ifEmpty {
            assets.open("landmarks/replaced.txt").bufferedReader().useLines { lines ->
                lines.map { it.toLong() }.toSet()
            }
        }
        check(replaced.isNotEmpty())
        val filter = """["!has","hide_3d"]"""
        val exclude = """["!in","${'$'}id",${replaced.joinToString(",")}]"""
        ids = replaced
        // Older MapLibre caches still contain the combined extrusions.
        // Keep versioning internal to the app (stripped by OfflineTiles).
        base.replace("https://tiles.openfreemap.org/planet",
            "https://tiles.openfreemap.org/planet?${OfflineTiles.LANDMARK_CACHE}")
            .replace(filter, """["all",$filter,$exclude]""")
    }.getOrElse {
        Log.w("PrioCity", "Keeping standard buildings", it)
        base
    }

    fun install(style: Style, surface: View, road: MapLibreMap, night: Boolean): FlagFrames? {
        if (ids.isEmpty()) return null
        val frames = FlagFrames(surface, road)
        val host = create(surface.context.assets, night, frames)
        if (host == 0L) return null
        // Map annotations are distinct from the names painted along streets.
        val anchor = if (style.getLayer("elevation-labels") != null) "elevation-labels" else "route-border"
        style.addLayerBelow(CustomLayer(ID, host), anchor)
        return frames
    }
}

/** Only a visible flag requests another map frame. The GL thread holds
 * a weak reference to this callback, scoped to one map and style. */
internal class FlagFrames(private val surface: View, private val road: MapLibreMap) :
    Runnable, Choreographer.FrameCallback {
    // Capture the UI thread's clock here, never in the GL callback.
    private val clock = Choreographer.getInstance()
    private var active = false
    private var closed = false
    private var posted = false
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
                !ValueAnimator.areAnimatorsEnabled()) {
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
        active = false
        cancel()
    }
}
