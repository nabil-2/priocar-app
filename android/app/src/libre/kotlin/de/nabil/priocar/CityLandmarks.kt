package de.nabil.priocar

import android.content.res.AssetManager
import android.util.Log
import androidx.annotation.Keep
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CustomLayer

/** Shared by phone, radio and projected views. No additional tile requests. */
@Keep
internal object CityLandmarks {
    const val ID = "hamburg-landmarks"
    private external fun create(assets: AssetManager, night: Boolean): Long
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

    fun install(style: Style, assets: AssetManager, night: Boolean) {
        if (ids.isEmpty()) return
        val host = create(assets, night)
        if (host == 0L) return
        // Map annotations are distinct from the names painted along streets.
        val anchor = if (style.getLayer("elevation-labels") != null) "elevation-labels" else "route-border"
        style.addLayerBelow(CustomLayer(ID, host), anchor)
    }
}
