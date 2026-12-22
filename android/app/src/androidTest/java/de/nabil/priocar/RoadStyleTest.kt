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
}
