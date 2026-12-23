package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RoadStyleTest {
    private val layers by lazy {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val style = assets.open("road-style.json").bufferedReader().use { JSONObject(it.readText()) }
        val list = style.getJSONArray("layers")
        (0 until list.length()).map(list::getJSONObject).associateBy { it.getString("id") }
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

    @Test fun roadsAndLabelsSitAboveFullHeightBuildings() {
        val order = layers.keys.toList()
        val buildings = layers.getValue("buildings")
        val paint = buildings.getJSONObject("paint")
        val top = paint.getJSONArray("fill-extrusion-height").toString()
        assertTrue(top.contains("render_height"))
        assertFalse(top.contains("\"min\""))
        assertFalse(top.contains("\"*\""))
        assertTrue(paint.getJSONArray("fill-extrusion-base").toString().contains("render_min_height"))
        assertEquals("none", layers.getValue("footprints").getJSONObject("layout").getString("visibility"))
        for (layer in listOf("street", "route-border", "route", "next", "road-names")) {
            assertTrue(order.indexOf(layer) > order.indexOf("buildings"))
        }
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
