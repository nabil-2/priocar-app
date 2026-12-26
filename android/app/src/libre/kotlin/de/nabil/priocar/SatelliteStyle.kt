package de.nabil.priocar

import org.json.JSONArray
import org.json.JSONObject

/** Render rasters between the base colours and all interactive vector features.
 * No satellite source is added to the standard style or offline downloads.
 */
internal object SatelliteStyle {
    const val WORLD = "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/g/{z}/{y}/{x}.jpg"
    const val AERIAL = "https://geodienste.hamburg.de/wms_dop_zeitreihe_unbelaubt?VERSION=1.3.0&SERVICE=WMS" +
        "&REQUEST=GetMap&LAYERS=dop_zeitreihe_unbelaubt&TIME=2026&STYLES=&FORMAT=image/png" +
        "&TRANSPARENT=TRUE&WIDTH=512&HEIGHT=512&CRS=EPSG:3857&BBOX={bbox-epsg-3857}"
    fun apply(json: String, night: Boolean): String {
        val root = JSONObject(json)
        val sources = root.getJSONObject("sources")
        val layers = root.getJSONArray("layers")
        val result = JSONArray()

        fun image(name: String, tile: String, size: Int, from: Int, to: Int,
                  credit: String, bounds: JSONArray? = null) {
            val source = JSONObject().put("type", "raster").put("tiles", JSONArray().put(tile))
                .put("tileSize", size).put("minzoom", from).put("maxzoom", to)
                .put("attribution", credit)
            if (bounds != null) source.put("bounds", bounds)
            sources.put(name, source)
            result.put(JSONObject().put("id", name).put("source", name).put("type", "raster")
                .put("minzoom", if (bounds != null) from - 1 else from).put("paint", JSONObject()
                    .put("raster-fade-duration", 240)
                    .put("raster-brightness-max", if (night) .43 else .96)
                    .put("raster-saturation", if (night) -.32 else .02)))
        }

        for (i in 0 until layers.length()) {
            val layer = layers.getJSONObject(i)
            val paint = layer.optJSONObject("paint")
            when (layer.getString("id")) {
                "footprints" -> {
                    image("orbital", WORLD, 256, 0, 14,
                        "EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2025)")
                    // App zoom is MapLibre zoom + 1. Ask for the next XYZ
                    // level, preserving 512 physical pixels per 256 dp.
                    image("orthophoto", AerialTile.TEMPLATE, 256, AerialTile.MIN, AerialTile.MAX,
                        "DOP der Länder · Quellen und Lizenzen in der Karte",
                        JSONArray("[5.7,47.15,15.2,55.2]"))
                    paint?.put("fill-opacity", .05)
                }
                "buildings" -> paint?.put("fill-extrusion-color", if (night) "#354053" else "#a5a29b")
                    ?.put("fill-extrusion-opacity", .23)
                "street", "local" -> paint?.put("line-opacity", .36)?.put("line-color", "#ffefcc")
                "local-border","street-border","street-edge","local-edge" -> paint?.put("line-opacity", .32)
                "rail","foot" -> paint?.put("line-opacity", .34)
                "road-names","towns" -> paint?.put("text-color","#ffffff")
                    ?.put("text-halo-color", "#182437")?.put("text-halo-width", 1.6)
            }
            result.put(layer)
        }
        return root.put("layers", result).toString()
    }
}
