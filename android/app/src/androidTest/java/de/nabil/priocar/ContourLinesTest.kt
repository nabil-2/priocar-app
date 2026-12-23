package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ContourLinesTest {
    @Test fun straightSlopeInterpolatesCrossingsAndDistinguishesIndexLines() {
        val frame = ContourWindow(360, 178, 175, 183, 180, 20)
        val data = frame.draw({ _, lon -> (lon + 2) * 41 }) { false }
        val lines = JSONObject(checkNotNull(data)).getJSONArray("features")
        assertEquals(10, lines.length())
        val labels = mutableSetOf<String>()
        repeat(lines.length()) {
            val feature = lines.getJSONObject(it)
            val properties = feature.getJSONObject("properties")
            val label = properties.getString("label")
            labels += label
            assertEquals(if (label == "200 m") 1 else 0, properties.getInt("index"))
            val points = feature.getJSONObject("geometry").getJSONArray("coordinates")
            assertEquals(6, points.length())
            repeat(points.length()) { i ->
                assertEquals(label.substringBefore(' ').toDouble() / 41 - 2,
                    points.getJSONArray(i).getDouble(0), .00001)
            }
        }
        assertEquals((1..10).map { "${it*20} m" }.toSet(), labels)
    }

    @Test fun closesSummitsButNeverBridgesMissingDataOrSea() {
        val hill = doubleArrayOf(0.0,0.0,0.0, 0.0,75.0,0.0, 0.0,0.0,0.0)
        val rings = mutableListOf<Int>()
        ContourLines.trace(3, hill, 20) { z, path ->
            assertSame(path.first(), path.last())
            assertEquals(5, path.size)
            rings.add(z)
        }
        assertEquals(listOf(20,40,60), rings.sorted())
        hill[1] = Double.NaN
        ContourLines.trace(3, hill, 20) { _, path -> assertNotSame(path.first(), path.last()) }
        ContourLines.trace(3, DoubleArray(9) { -it.toDouble() }, 1) { _, _ -> fail() }
    }

    @Test fun saddleDoesNotJoinIndependentRidges() {
        var count = 0
        ContourLines.trace(2, doubleArrayOf(15.0,0.0,0.0,15.0), 10) { _, path ->
            assertEquals(2, path.size)
            assertEquals(path.first().x < .5, path.last().x < .5)
            count++
        }
        assertEquals(2, count)
    }

    @Test fun boundedIndependentOfDisplayScaleAndCancelledOnStyleSwitch() {
        for (high in listOf(false, true)) {
            val frame = checkNotNull(ContourWindow.around(14.1, 46.5, 10.1, 46.9, 10.7, 46.2, high))
            assertTrue((frame.bottom-frame.top+1) * (frame.right-frame.left+1) <= if (high) 122880 else 55296)
            assertNull(frame.draw({ _, _ -> error("cancelled") }) { true })
        }
        assertNull(ContourWindow.around(6.0, 0.0, -180.0, 80.0, 180.0, -80.0, true))
        val dateLine = checkNotNull(ContourWindow.around(13.2,0.0,179.985,0.015,-179.985,-0.01,true))
        val empty = dateLine.draw({ _, lon -> assertTrue(lon in -180.0..180.0); null }) { false }
        assertEquals(TerrainContours.EMPTY, empty)
    }

    @Test fun reliefUnderRoadsAndWaterWithLabelsAndNoExtraTerrainRequests() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val base = context.assets.open("road-style.json").bufferedReader().use { it.readText() }
        for (night in listOf(false, true)) {
            val root = JSONObject(TerrainStyle.apply(base, night))
            val layers = root.getJSONArray("layers")
            val ids = List(layers.length()) { layers.getJSONObject(it).getString("id") }
            assertEquals("geojson", root.getJSONObject("sources").getJSONObject(TerrainStyle.LINES).getString("type"))
            for (id in listOf("elevation-lines","elevation-labels","summits")) {
                assertTrue(ids.indexOf(id) > ids.indexOf(TerrainStyle.LAYER))
                assertTrue(ids.indexOf(id) < ids.indexOf("route-border"))
                if (id != "elevation-lines") assertTrue(ids.indexOf(id) > ids.indexOf("buildings"))
                if (id == "elevation-lines") assertTrue(ids.indexOf(id) < ids.indexOf("water"))
            }
        }
    }
}
