package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Color
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import org.junit.Assert.*
import org.junit.Test
import org.maplibre.geojson.Feature
import org.maplibre.geojson.Polygon

class PhotoRoofsTest {
    private val center = PhotoRoofs.XY(1114000.0, 7085800.0)
    private val view = PhotoRoofs.Viewport(center, true)
    private val tile = PhotoRoofs.Tile(center.x - 256, center.y + 256, 512.0,
        Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) })

    private fun rectangle(r: Double) = listOf(-r to -r, r to -r, r to r, -r to r, -r to -r).map {
        PhotoRoofs.XY(center.x + it.first, center.y + it.second).point()
    }

    private fun building(r: Double = 8.0) = Feature.fromGeometry(
        Polygon.fromLngLats(listOf(rectangle(r), rectangle(2.0).reversed()))).apply {
            addNumberProperty("render_height", 14)
        }

    private fun sample(features: List<Feature>, full: Boolean = true, night: Boolean = false) =
        PhotoRoofs.sample(view.copy(full = full), listOf(tile), features, night)

    @Test fun projectedTilesUseTopLeftImageOriginAndDoNotSmearMissingPixels() {
        val url = SatelliteStyle.AERIAL.replace("{bbox-epsg-3857}", "1113744,7085544,1114256,7086056")
        tile.pixels.setPixel(255, 254, Color.BLUE)
        tile.pixels.setPixel(255, 257, Color.TRANSPARENT)
        val bytes = ByteArrayOutputStream().apply {
            tile.pixels.compress(Bitmap.CompressFormat.PNG, 100, this)
        }.toByteArray()
        val decoded = PhotoRoofs.decode(url, bytes)!!
        assertEquals(Color.BLUE, decoded.pixel(center.x - .5, center.y + 1.5))
        assertEquals(Color.RED, decoded.pixel(center.x + .5, center.y + 1.5))
        assertNull(decoded.pixel(center.x - .5, center.y - 1.5))
        assertNull(decoded.pixel(center.x - 257, center.y))
        assertNull(PhotoRoofs.decode(url.replace("1114256", "1114500"), bytes))
        assertNull(PhotoRoofs.decode(url.replace("7086056", "NaN"), bytes))
        assertNull(PhotoRoofs.decode(url, byteArrayOf(1, 2, 3)))
    }

    @Test fun roofsRespectHeightAndCourtyardsAcrossDuplicateVectorTiles() {
        val cells = sample(listOf(building(), building()))
        assertTrue(cells.isNotEmpty())
        var area = 0.0
        for (f in cells) {
            assertEquals(14.0, f.getNumberProperty("base").toDouble(), .001)
            assertEquals(14.14, f.getNumberProperty("top").toDouble(), .001)
            assertEquals("#ff0000", f.getStringProperty("tint"))
            val loop = (f.geometry() as Polygon).coordinates().single().map {
                val p = PhotoRoofs.project(it.longitude(), it.latitude())
                PhotoRoofs.XY(p.x - center.x, p.y - center.y)
            }
            assertTrue(loop.all { abs(it.x) <= 8.001 && abs(it.y) <= 8.001 })
            assertTrue(abs(loop.dropLast(1).map { it.x }.average()) >= 1.999 ||
                abs(loop.dropLast(1).map { it.y }.average()) >= 1.999)
            area += abs(loop.zipWithNext().sumOf { (a, b) -> a.x * b.y - a.y * b.x }) / 2
        }
        assertEquals(16.0 * 16 - 4.0 * 4, area, .01)
    }

    @Test fun roofTintSoftensContrastButFollowsTheImageAcrossTileBoundaries() {
        val west = PhotoRoofs.Tile(center.x - 512, center.y + 256, 512.0, tile.pixels)
        val east = PhotoRoofs.Tile(center.x, center.y + 256, 512.0,
            Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.BLUE) })
        val ring = rectangle(8.0)
        val triangle = Feature.fromGeometry(Polygon.fromLngLats(listOf(listOf(ring[0], ring[1], ring[2], ring[0]))))
        val cells = PhotoRoofs.sample(view, listOf(east, west), listOf(triangle), false)
        val western = mutableListOf<Int>()
        val eastern = mutableListOf<Int>()
        for (f in cells) {
            assertEquals(8.0, f.getNumberProperty("base").toDouble(), .001)
            val color = Color.parseColor(f.getStringProperty("tint"))
            assertEquals(0, Color.green(color))
            val points = (f.geometry() as Polygon).coordinates().single()
            val xs = points.map { p ->
                val q = PhotoRoofs.project(p.longitude(), p.latitude())
                assertTrue(q.y - center.y <= q.x - center.x + .001)
                q.x - center.x
            }
            if (xs.all { it < -.01 }) western.add(color)
            if (xs.all { it > .01 }) eastern.add(color)
        }
        assertTrue(western.isNotEmpty() && eastern.isNotEmpty())
        val red = western.map { Color.red(it) }.average() - eastern.map { Color.red(it) }.average()
        val blue = eastern.map { Color.blue(it) }.average() - western.map { Color.blue(it) }.average()
        assertTrue(red in 10.0..55.0)
        assertTrue(blue in 10.0..55.0)
        // Blue occupies three quarters of this triangle. It should dominate
        // the base tint even when many small cells touch the diagonal edge.
        assertTrue(eastern.all { Color.blue(it) > 160 })
    }

    @Test fun fallbackAndWorkLimitsPreserveExistingBuildings() {
        val roof = building(28.0)
        val day = sample(listOf(roof))
        val low = sample(listOf(roof), full = false)
        assertTrue(low.size in 1 until day.size)
        assertTrue(day.size <= 1800)
        assertTrue(low.size <= 850)
        assertEquals("#6e0000", sample(listOf(roof), night = true).first().getStringProperty("tint"))
        assertTrue(PhotoRoofs.sample(view, emptyList(), listOf(roof), false).isEmpty())
        tile.pixels.eraseColor(Color.TRANSPARENT)
        assertTrue(sample(listOf(roof)).isEmpty())
        tile.pixels.eraseColor(Color.RED)
        roof.addBooleanProperty("hide_3d", true)
        assertTrue(sample(listOf(roof)).isEmpty())
    }
}
