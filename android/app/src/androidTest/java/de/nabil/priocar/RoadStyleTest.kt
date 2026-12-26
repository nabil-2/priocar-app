package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RoadStyleTest {
    @Test fun reliefKeepsStandardRoadPaintAtEveryZoomInBothPalettes() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val day = assets.open("road-style.json").bufferedReader().use { it.readText() }
        fun paint(json: String): Map<String, String> {
            val layers = JSONObject(json).getJSONArray("layers")
            return (0 until layers.length()).map(layers::getJSONObject)
                .filter { it.getString("id") in setOf("street", "street-border", "local", "local-border") }
                .associate { it.getString("id") to it.getJSONObject("paint").toString() }
        }
        for (night in listOf(false, true)) {
            val standard = if (night) nightStyle(day) else day
            val expected = paint(standard)
            assertEquals(4, expected.size)
            assertEquals(expected, paint(TerrainStyle.apply(standard, night)))
            for (id in listOf("local", "street")) {
                assertFalse(expected.getValue(id).contains("#ffffff"))
                assertTrue(expected.getValue(id).contains(if (night) "#4d6176" else "#e7edf1"))
            }
            assertTrue(expected.getValue("street").contains(if (night) "#9b7851" else "#ffde91"))
        }
    }

    private val layers by lazy {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val style = assets.open("road-style.json").bufferedReader().use { JSONObject(it.readText()) }
        val list = style.getJSONArray("layers")
        (0 until list.length()).map(list::getJSONObject).associateBy { it.getString("id") }
    }

    @Test fun nightLightsOverlapAtEveryScaleAndDoNotRequestNewData() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val base = assets.open("road-style.json").bufferedReader().use { it.readText() }
        for (input in listOf(base, TerrainStyle.apply(base, true), SatelliteStyle.apply(base, true))) {
            val result = JSONObject(NightLights.apply(input))
            assertEquals(JSONObject(input).getJSONObject("sources").toString(), result.getJSONObject("sources").toString())
            val layers = result.getJSONArray("layers")
            val ids = (0 until layers.length()).map { layers.getJSONObject(it).getString("id") }
            assertTrue(ids.indexOf("night-lamps") in 0 until ids.indexOf("pavement-route-border"))
            assertTrue(ids.indexOf("night-towns") in 0 until ids.indexOf("water"))
            val lights = (0 until layers.length()).map(layers::getJSONObject)
                .filter { it.getString("id").startsWith("night-") }
            assertEquals(4, lights.size)
            for (zoom in 6..16) assertTrue(lights.any {
                it.getInt("minzoom") <= zoom && it.getInt("maxzoom") > zoom
            })
            // A visible last overlap with façade windows, then fade out
            // before street scale so road markings remain legible.
            val lamps = lights.single { it.getString("id") == "night-lamps" }
            val stops = lamps.getJSONObject("paint").getJSONArray("line-opacity")
            val n = stops.length()
            assertEquals(16, stops.getInt(n - 4))
            assertTrue(stops.getDouble(n - 3) in 0.01..0.15)
            assertEquals(0.0, stops.getDouble(n - 1), 0.0)
            assertTrue(lights.all { it.getString("source") == "streets" })
        }
    }

    @Test fun splitRoadsHaveNoRingsAtTheirEndpoints() {
        // With a gap the cap outlines a semicircle on each side of a split.
        // Keep the solid road rounded so real bends and junctions stay closed.
        for (base in listOf("local", "street")) {
            val edge = layers.getValue("$base-edge")
            assertTrue(edge.getJSONObject("paint").has("line-gap-width"))
            val layout = edge.getJSONObject("layout")
            assertEquals("butt", layout.optString("line-cap", "butt"))
            assertEquals("round", layout.getString("line-join"))
            assertEquals("round", layers.getValue(base).getJSONObject("layout").getString("line-cap"))
        }
    }

    @Test fun namesFollowTheRoadWithoutASidewaysOffset() {
        val names = layers.getValue("road-names")
        val layout = names.getJSONObject("layout")
        assertEquals("line", layout.getString("symbol-placement"))
        assertEquals("center", layout.optString("text-anchor", "center"))
        assertEquals("map", layout.getString("text-rotation-alignment"))
        for (i in 0..1) {
            assertEquals(0.0, layout.optJSONArray("text-offset")?.getDouble(i) ?: 0.0, 0.0)
            val paint = names.getJSONObject("paint")
            assertEquals(0.0, paint.optJSONArray("text-translate")?.getDouble(i) ?: 0.0, 0.0)
        }
    }

    @Test fun onlyTheStartOfGuidanceNeedsLineProgress() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val base = assets.open("road-style.json").bufferedReader().use { it.readText() }
        for (input in listOf(base, nightStyle(base), TerrainStyle.apply(base, true), SatelliteStyle.apply(base, true))) {
            val style = JSONObject(input)
            val sources = style.getJSONObject("sources")
            assertTrue(sources.getJSONObject("rising").getBoolean("lineMetrics"))
            for (name in listOf("approach", "rest")) {
                assertFalse(sources.getJSONObject(name).optBoolean("lineMetrics"))
            }
            val list = style.getJSONArray("layers")
            val layers = (0 until list.length()).map(list::getJSONObject).associateBy { it.getString("id") }
            val order = layers.keys.toList()
            for (prefix in listOf("", "pavement-")) for (suffix in listOf("", "-border")) {
                val name = prefix + "rise" + suffix
                val layer = layers.getValue(name)
                val regular = layers.getValue(prefix + "next" + suffix)
                assertEquals("rising", layer.getString("source"))
                val paint = layer.getJSONObject("paint")
                val reference = regular.getJSONObject("paint")
                assertTrue(paint.getJSONArray("line-gradient").toString().contains("line-progress"))
                for (key in listOf("line-width", "line-gap-width", "line-opacity")) {
                    // Both ramp casings are hollow so two translucent
                    // strokes cannot compound at the centre of the lane.
                    val widths = if (suffix == "-border" && key != "line-opacity")
                        layers.getValue("next-border").getJSONObject("paint") else reference
                    assertEquals("$name $key", widths.opt(key)?.toString(), paint.opt(key)?.toString())
                }
                assertFalse(paint.has("line-dasharray"))
                assertEquals(prefix.isEmpty(), order.indexOf(name) > order.indexOf("buildings"))
                assertTrue(order.indexOf(name) < order.indexOf("road-names"))
            }
        }
    }

    @Test fun roadPaintStaysOnTheGroundAndLabelsRemainAboveDirections() {
        val order = layers.keys.toList()
        val buildings = layers.getValue("buildings")
        val paint = buildings.getJSONObject("paint")
        val top = paint.getJSONArray("fill-extrusion-height").toString()
        assertTrue(top.contains("render_height"))
        assertFalse(top.contains("\"min\""))
        assertFalse(top.contains("\"*\""))
        assertTrue(paint.getJSONArray("fill-extrusion-base").toString().contains("render_min_height"))
        assertEquals("none", layers.getValue("footprints").getJSONObject("layout").getString("visibility"))
        assertEquals(1.0, paint.getDouble("fill-extrusion-opacity"), 0.0)
        for ((key, layer) in layers) {
            when (layer.optString("source-layer")) {
                "transportation" -> assertTrue(key, order.indexOf(key) < order.indexOf("buildings"))
                // MapLibre places warning pins between the route and the names.
                // StreetLabelOcclusion reserves space at roof edges.
                "transportation_name" -> {
                    assertTrue(key, order.indexOf(key) > order.indexOf("buildings"))
                    for (line in listOf("route-border", "next-border", "route", "next")) {
                        assertTrue(key, order.indexOf(line) in 0 until order.indexOf(key))
                    }
                }
            }
        }
        for (layer in listOf("route-border", "next-border", "route", "next")) {
            val ground = layers.getValue("pavement-$layer")
            assertEquals(layers.getValue("buildings").getDouble("minzoom"), layers.getValue(layer).getDouble("minzoom"), 0.0)
            assertFalse(ground.has("minzoom"))
            assertTrue(order.indexOf("pavement-$layer") < order.indexOf("buildings"))
            assertTrue(order.indexOf(layer) > order.indexOf("buildings"))
            assertEquals(ground.getString("source"), layers.getValue(layer).getString("source"))
            val solid = ground.getJSONObject("paint")
            val veil = layers.getValue(layer).getJSONObject("paint")
            assertFalse(ground.getJSONObject("layout").has("visibility"))
            assertFalse(layers.containsKey("flat-$layer"))
            for (paint in listOf(solid, veil)) assertFalse(paint.has("line-dasharray"))
            assertEquals(solid.get("line-color").toString(), veil.get("line-color").toString())
            assertTrue(veil.getDouble("line-opacity") in 0.20..0.45)
            val width = solid.getJSONArray("line-width")
            assertEquals("interpolate", width.getString(0))
            assertEquals(2.0, width.getJSONArray(1).getDouble(1), .001)
            assertEquals("zoom", width.getJSONArray(2).getString(0))
            val border = layer.endsWith("-border")
            val fill = veil.getJSONArray(if (border) "line-gap-width" else "line-width")
            assertEquals(width.length(), fill.length())
            for (i in 3 until width.length() step 2) {
                val z = width.getDouble(i)
                assertEquals(z, fill.getDouble(i), .001)
                // Lane scaling is shared with the orbit camera. At lower
                // zooms preserve a minimum thickness for readability.
                val lane = VehicleCamera.lanePixels(z + 1, 1f).coerceAtLeast(11.0)
                assertEquals(lane - 3.5, fill.getDouble(i + 1), .01)
                assertEquals(if (border) lane else lane - 3.5, width.getDouble(i + 1), .01)
            }
            if (border) {
                assertEquals("#113f95", solid.getString("line-color"))
                assertEquals(1.75, veil.getDouble("line-width"), .001)
            } else {
                val color = solid.getJSONArray("line-color")
                assertEquals("match", color.getString(0))
                assertEquals("flow", color.getJSONArray(1).getJSONArray(1).getString(1))
                for ((level, expected) in listOf("#23ab70", "#f59516", "#ee4234").withIndex()) {
                    assertEquals(level, color.getInt(2 + 2 * level))
                    assertEquals(expected, color.getString(3 + 2 * level))
                }
                assertEquals("#267bff", color.getString(8))
            }
        }
    }

    @Test fun buildingsAlsoOccludeBothTrafficOverlaysInEveryBaseMap() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val base = assets.open("road-style.json").bufferedReader().use { it.readText() }
        for (night in listOf(false, true)) {
            for (scene in listOf(base, SatelliteStyle.apply(base, night), TerrainStyle.apply(base, night))) {
                val overlays = mapOf(
                    "traffic-flow" to TrafficFlow.apply(scene, night),
                    "tomtom-flow" to TomTomFlow.apply(scene, night))
                for ((name, style) in overlays) {
                    val list = JSONObject(style).getJSONArray("layers")
                    val order = (0 until list.length()).map { list.getJSONObject(it).getString("id") }
                    assertTrue(name, order.indexOf("street") < order.indexOf(name))
                    assertTrue(name, order.indexOf(name) < order.indexOf("road-names"))
                    assertTrue(name, order.indexOf(name) < order.indexOf("pavement-route-border"))
                    assertTrue(name, order.indexOf("pavement-route-border") < order.indexOf("buildings"))
                    assertTrue(name, order.indexOf("next") < order.indexOf("road-names"))
                    assertTrue(name, order.indexOf("buildings") < order.indexOf("route-border"))
                    val walls = list.getJSONObject(order.indexOf("buildings")).getJSONObject("paint")
                    assertEquals(1.0, walls.getDouble("fill-extrusion-opacity"), 0.0)
                }
            }
        }
    }

    @Test fun streetNameClearanceReservesRoofEdgesAndIncreasesWithTilt() {
        val overhead = StreetLabelOcclusion.projectedScale(0.0, 53.55)
        assertTrue(overhead > 0)
        assertTrue(overhead < StreetLabelOcclusion.projectedScale(20.0, 53.55))
        val hamburg = StreetLabelOcclusion.projectedScale(54.0, 53.55)
        assertEquals(2.28, hamburg, .02)
        assertTrue(hamburg > StreetLabelOcclusion.projectedScale(54.0, 0.0))
        assertTrue(hamburg > StreetLabelOcclusion.projectedScale(30.0, 53.55))
    }

    @Test fun buildingsDefaultOnAndPersistInIndependentPhoneAndProjectionDeltas() {
        val phone = RoadFrames()
        val car = RoadFrames()
        assertTrue(phone.decode(emptyMap<String, Any>()).buildings3d)
        assertFalse(phone.decode(mapOf("buildings3d" to false)).buildings3d)
        assertTrue(car.decode(mapOf("performanceMode" to false), true).buildings3d)
        assertFalse(car.decode(mapOf("buildings3d" to false), true).buildings3d)
        assertFalse(car.decode(emptyMap<String, Any>(), true).copy(focus = true).buildings3d)
        assertFalse(phone.decode(mapOf("performanceMode" to true)).buildings3d)
        assertTrue(phone.decode(mapOf("buildings3d" to true)).buildings3d)
    }
}
