package de.nabil.priocar

import org.json.JSONArray
import org.json.JSONObject

/**
 * Overlapping scales connect the satellite night mosaic with individual
 * windows. Use the already loaded vector features, never a new network
 * source or an unbounded list of buildings. Water covers urban land fills.
 */
internal object NightLights {
    private const val DISTRICTS = """
        {"id":"night-districts","type":"fill","source":"streets","source-layer":"landuse",
         "minzoom":5,"maxzoom":16,
         "filter":["in","class","residential","commercial","retail","industrial","hospital","university"],
         "paint":{"fill-color":"#df934b","fill-antialias":false,
          "fill-opacity":["interpolate",["linear"],["zoom"],5,0,9,0.19,12,0.13,16,0]}}
    """
    private const val TOWNS = """
        {"id":"night-towns","type":"circle","source":"streets","source-layer":"place",
         "minzoom":4,"maxzoom":12,
         "filter":["in","class","city","town","village","suburb","neighbourhood"],
         "paint":{"circle-color":"#ffc175","circle-blur":0.93,
          "circle-radius":["interpolate",["linear"],["zoom"],4,2,8,
            ["match",["get","class"],"city",22,"town",9,4],11,
            ["match",["get","class"],"city",34,"town",17,8]],
          "circle-opacity":["interpolate",["linear"],["zoom"],4,0,7,0.73,9,0.52,10.5,0.2,11.8,0]}}
    """
    private const val ARTERIES = """
        {"id":"night-arteries","type":"line","source":"streets","source-layer":"transportation",
         "minzoom":6,"maxzoom":16,"filter":["all",["!=","brunnel","tunnel"],
           ["in","class","motorway","trunk","primary","secondary","tertiary","residential","minor"]],
         "layout":{"line-cap":"round","line-join":"round"},
         "paint":{"line-color":"#ffb25d","line-blur":3,
          "line-width":["interpolate",["linear"],["zoom"],6,1,11,3.8,15,7],
          "line-opacity":["interpolate",["linear"],["zoom"],6,0,9,0.63,12,0.43,16,0]}}
    """
    private const val LIGHTS = """
        {"id":"night-lamps","type":"line","source":"streets","source-layer":"transportation",
         "minzoom":6,"maxzoom":17,"filter":["all",["!=","brunnel","tunnel"],
           ["in","class","motorway","trunk","primary","secondary","tertiary","residential","minor","living_street"]],
         "layout":{"line-cap":"round","line-join":"round"},
         "paint":{"line-color":"#ffdf95","line-dasharray":[0.16,4.9],
          "line-width":["interpolate",["linear"],["zoom"],6,0.65,10,0.93,13,1.3,16,1.5],
          "line-opacity":["interpolate",["linear"],["zoom"],6,0,7.5,0.62,10,0.76,13,0.85,14.5,0.42,16,0.08,16.7,0]}}
    """

    fun apply(base: String): String {
        val style = JSONObject(base)
        val old = style.getJSONArray("layers")
        val next = JSONArray()
        for (i in 0 until old.length()) {
            val layer = old.getJSONObject(i)
            when (layer.getString("id")) {
                // Place points also occur in ports and at river crossings.
                // Keep their glow under water polygons and road markings.
                "water" -> {
                    next.put(JSONObject(DISTRICTS))
                    next.put(JSONObject(TOWNS))
                }
                "local-border" -> next.put(JSONObject(ARTERIES))
                "pavement-route-border" -> next.put(JSONObject(LIGHTS))
            }
            next.put(layer)
        }
        return style.put("layers", next).toString()
    }
}
