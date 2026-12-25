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
    const val LINES = "terrain-contours"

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
            .put("tiles", JSONArray().put(BASE + "{z}/{x}/{y}.png?${TerrainRepair.VERSION}"))
            .put("attribution", CREDIT))
        root.getJSONObject("sources").put(LINES, JSONObject()
            .put("type", "geojson").put("maxzoom", 17).put("tolerance", .22)
            .put("data", JSONObject(TerrainContours.EMPTY)))
        val layer = JSONObject().put("id", LAYER).put("type", "hillshade").put("source", SOURCE)
            .put("paint", JSONObject()
                .put("hillshade-illumination-anchor", "map")
                .put("hillshade-illumination-direction", 315)
                .put("hillshade-exaggeration", JSONArray()
                    .put("interpolate").put(JSONArray().put("linear")).put(JSONArray().put("zoom"))
                    .put(14).put(if (night) .94 else .97).put(18).put(.34).put(20).put(.18))
                .put("hillshade-shadow-color", if (night) "#010204" else "#393331")
                .put("hillshade-highlight-color", if (night) "#93abca" else "#fffbee")
                .put("hillshade-accent-color", if (night) "#0b1019" else "#8d8174"))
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
                ordered.put(JSONObject("""
                    {"id":"elevation-lines","type":"line","source":"$LINES","minzoom":8,"maxzoom":18,
                     "layout":{"line-join":"round","line-cap":"round"},
                     "paint":{"line-color":"${if (night) "#a9c5d6" else "#584334"}",
                        "line-width":["case",["==",["get","index"],1],0.95,0.65],
                        "line-opacity":["case",["==",["get","index"],1],0.39,0.24]}}
                """))
                ordered.put(JSONObject("""
                    {"id":"national-border","type":"line","source":"streets","source-layer":"boundary",
                     "minzoom":5,"filter":["all",["==","admin_level",2],["!=","maritime",1]],
                     "paint":{"line-color":"${if (night) "#d0c0da" else "#44354b"}","line-opacity":0.82,
                        "line-width":["interpolate",["linear"],["zoom"],5,0.6,13,1.65,17,2.1]}}
                """))
                inserted = true
            }
            // A pass often has buildings at its very highest point. Keep the
            // entire label readable above the roofs and behind route guidance.
            if (id == "route-border") {
                ordered.put(JSONObject("""
                    {"id":"elevation-labels","type":"symbol","source":"$LINES","minzoom":10,"maxzoom":18,
                     "filter":["==","index",1],
                     "layout":{"symbol-placement":"line","symbol-spacing":505,"text-field":["get","label"],
                        "text-font":["Noto Sans Regular"],"text-size":10,"text-max-angle":28,
                        "text-padding":8,"text-pitch-alignment":"map","text-rotation-alignment":"map"},
                     "paint":{"text-color":"${if (night) "#d5eee4" else "#4b3b32"}","text-opacity":0.70,
                        "text-halo-width":1,"text-halo-color":"${if (night) "#202c34" else "#f7efdc"}"}}
                """))
                ordered.put(JSONObject("""
                    {"id":"summits","type":"symbol","source":"streets","source-layer":"mountain_peak",
                     "minzoom":9,"maxzoom":16,
                     "filter":["all",["has","name"],["has","ele"],["in","class","peak","saddle","volcano"]],
                     "layout":{"text-field":["concat",["coalesce",["get","name:de"],["get","name"]],"\n",["to-string",["get","ele"]]," m"],
                        "text-font":["Noto Sans Bold"],"text-size":11,"text-max-width":12,"text-padding":14,
                        "symbol-sort-key":["case",["==",["get","class"],"saddle"],0,["number",["get","rank"],100]]},
                     "paint":{"text-color":"${if (night) "#f4f4fd" else "#473d39"}",
                        "text-halo-width":1.5,"text-halo-color":"${if (night) "#132332" else "#fffefa"}"}}
                """))
            }
            val paint = item.optJSONObject("paint")
            when (id) {
                "land" -> paint?.put("background-color", if (night) "#262d3a" else "#f3e8d5")
                "parks" -> paint?.put("fill-color", if (night) "#213842" else "#a5debc")
                    ?.put("fill-opacity", .16)
                "water" -> paint?.put("fill-color", if (night) "#0d4164" else "#82cbee")
                "river" -> paint?.put("line-color", if (night) "#498ca7" else "#64c4e6")
                    ?.put("line-width", JSONArray("""["interpolate",["linear"],["zoom"],8,0.4,14,1.65,18,5]"""))
                "street-border" -> paint?.put("line-color", if (night) "#263045" else "#697b9b")
                "street" -> if (night) paint?.put("line-color", "#96b5e0") else paint?.put("line-color", JSONArray(
                    """["interpolate",["linear"],["zoom"],15,"#c0d4ff",17,"#ffffff",18,"#ffffff",19.75,"#b0bdc9"]"""))
                "cover" -> paint?.put("fill-color", JSONArray().put("match")
                    .put(JSONArray().put("get").put("class"))
                    .put(JSONArray().put("wood").put("forest")).put(if (night) "#1d3d40" else "#8aceac")
                    .put(JSONArray().put("grass").put("scrub")).put(if (night) "#26424b" else "#ace3c4")
                    .put("sand").put(if (night) "#363235" else "#efd9ae")
                    .put(JSONArray().put("ice").put("glacier").put("snow")).put(if (night) "#46576c" else "#f5f8fa")
                    .put("rock").put(if (night) "#383740" else "#f0e2ce")
                    .put(if (night) "#2a3840" else "#ede0ca"))
            }
            ordered.put(item)
        }
        if (!inserted) ordered.put(layer)
        return root.put("layers", ordered).toString()
    }
}
