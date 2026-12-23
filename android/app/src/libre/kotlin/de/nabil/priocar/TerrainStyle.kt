package de.nabil.priocar

import org.json.JSONArray
import org.json.JSONObject

/** Relief uses Mapzen's public, keyless Terrarium dataset. Keep the land fills
 * underneath it and the water, navigation layers and buildings above it. */
internal object TerrainStyle {
    const val BASE = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/"
    const val MAX_ZOOM = 15
    const val SOURCE = "terrain-dem"
    const val LAYER = "terrain-relief"

    // Registry: https://registry.opendata.aws/terrain-tiles/
    private const val CREDIT = """<a href="https://registry.opendata.aws/terrain-tiles/">Mapzen Terrain Tiles on AWS</a> · """ +
        """<a href="https://github.com/tilezen/joerd/blob/master/docs/attribution.md">""" +
        "ArcticDEM, Geoscience Australia, offene Daten Österreichs, Canada, " +
        "Copernicus EU-DEM, NOAA, INEGI, LINZ, Kartverket, Environment Agency, USGS</a>"

    fun apply(base: String, night: Boolean): String {
        val root = JSONObject(base)
        root.getJSONObject("sources").put(SOURCE, JSONObject()
            .put("type", "raster-dem").put("encoding", "terrarium")
            .put("tileSize", 256).put("minzoom", 0).put("maxzoom", MAX_ZOOM)
            .put("tiles", JSONArray().put(BASE + "{z}/{x}/{y}.png"))
            .put("attribution", CREDIT))
        val layer = JSONObject().put("id", LAYER).put("type", "hillshade").put("source", SOURCE)
            .put("paint", JSONObject()
                .put("hillshade-illumination-anchor", "map")
                .put("hillshade-illumination-direction", 315)
                .put("hillshade-exaggeration", if (night) .69 else .77)
                .put("hillshade-shadow-color", if (night) "#020409" else "#5c7080")
                .put("hillshade-highlight-color", if (night) "#70849b" else "#fffdf2")
                .put("hillshade-accent-color", if (night) "#101621" else "#77867b"))
        val layers = root.getJSONArray("layers")
        val ordered = JSONArray()
        val ground = setOf("land", "landuse", "parks", "cover")
        var inserted = false
        for (i in 0 until layers.length()) {
            val item = layers.getJSONObject(i)
            val id = item.getString("id")
            if (id == LAYER) continue
            if (!inserted && id !in ground) {
                ordered.put(layer)
                inserted = true
            }
            val paint = item.optJSONObject("paint")
            when (id) {
                "land" -> paint?.put("background-color", if (night) "#1c2330" else "#ede8da")
                "parks" -> paint?.put("fill-color", if (night) "#263a42" else "#b1d0a6")
                "cover" -> paint?.put("fill-color", JSONArray().put("match")
                    .put(JSONArray().put("get").put("class"))
                    .put(JSONArray().put("wood").put("forest")).put(if (night) "#283c43" else "#a5c69c")
                    .put(JSONArray().put("grass").put("scrub")).put(if (night) "#25333b" else "#cadbb2")
                    .put("sand").put(if (night) "#363235" else "#efd9ae")
                    .put(if (night) "#222e38" else "#dce3c8"))
            }
            ordered.put(item)
        }
        if (!inserted) ordered.put(layer)
        return root.put("layers", ordered).toString()
    }
}
