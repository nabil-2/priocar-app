package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.PointF
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class FuelMapTest {
    private fun row(id: Int, lon: Double, selected: Boolean = false, price: String = "1,679") =
        listOf(id, 50.0, lon, price, selected)

    @Test fun noPriceShowsAPumpAndKeepsTheSearchCrossBehindTheLabel() {
        val pins = FuelPins(false, 1f, 1f)
        val target = Bitmap.createBitmap(200, 190, Bitmap.Config.ARGB_8888)
        pins.replace(listOf(row(1,10.0,price="–")))
        pins.draw(Canvas(target),200,190) { PointF(100f,120f) }
        assertEquals(1,pins.hit(PointF(100f,95f)))
        // Filled pump base and housing, cut-out display, no red on top.
        assertEquals(0xff075bc9.toInt(),target.getPixel(96,98))
        assertEquals(0xffffffff.toInt(),target.getPixel(96,91))
        assertNotEquals(0xffcc3917.toInt(),target.getPixel(100,95))
        target.recycle()
    }

    @Test fun selectedStationGetsTheLabelAndCrowdedNeighboursKeepTheirAnchors() {
        val pins = FuelPins(false, 1f, 1f)
        val canvas = Canvas(Bitmap.createBitmap(320, 220, Bitmap.Config.ARGB_8888))
        pins.replace(listOf(row(1, 10.0), row(2, 10.2, true), row(3, 10.2), row(4, 11.5, price = "–")))
        pins.draw(canvas, 320, 220) { PointF(((it.longitude - 10) * 100 + 80).toFloat(), 120f) }
        assertEquals(2, pins.hit(PointF(100f, 95f)))
        assertNull(pins.hit(PointF(55f, 95f))) // hidden first label
        assertEquals(1, pins.hit(PointF(80f, 120f)))
        assertEquals(2, pins.hit(PointF(100f, 120f)))
        assertEquals(4, pins.hit(PointF(230f, 95f)))
        assertNull(pins.hit(PointF(170f, 120f)))

        // Zoom in. Both labels now fit, and the previous locations have no hit area.
        pins.draw(canvas, 320, 220) { PointF(((it.longitude - 10) * 600 + 80).toFloat(), 180f) }
        assertEquals(1, pins.hit(PointF(80f, 155f)))
        assertEquals(2, pins.hit(PointF(200f, 155f)))
        assertNull(pins.hit(PointF(100f, 95f)))
        assertNull(pins.hit(PointF(230f, 95f)))
    }

    @Test fun movingAndReplacingResultsCannotSelectOldOrInvalidPins() {
        val pins = FuelPins(true, 1f, 1f)
        val canvas = Canvas(Bitmap.createBitmap(240, 180, Bitmap.Config.ARGB_8888))
        pins.replace(listOf(row(8, 11.0)))
        val point = PointF(80f, 100f)
        pins.draw(canvas, 240, 180) { point }
        assertEquals(8, pins.hit(point))
        pins.replace(listOf(row(9, 12.0)))
        assertNull(pins.hit(point))
        pins.draw(canvas, 240, 180) { PointF(-1f, 100f) }
        assertNull(pins.hit(PointF(0f, 100f)))
        pins.replace(listOf(row(9, Double.NaN), row(10, -181.0), row(11, 12.0, price = ""), listOf(42)))
        pins.draw(canvas, 240, 180) { throw AssertionError("Invalid pin reached the map") }
        assertNull(pins.hit(point))
    }

    @Test fun dayAndNightPinsHaveContrastingDigitsAndStayInsideTheViewport() {
        for (dp in listOf(1, 3)) for (night in listOf(false, true)) {
            val pins = FuelPins(night, dp.toFloat(), 1.4f)
            val image = Bitmap.createBitmap(252 * dp, 154 * dp, Bitmap.Config.ARGB_8888)
            try {
                pins.replace(listOf(row(1, 10.0), row(2, 20.0, selected = true)))
                pins.draw(Canvas(image), image.width, image.height) {
                    if (it.longitude == 10.0) PointF(7f * dp, 8f * dp) else PointF(245f * dp, 145f * dp)
                }
                // Top left label below the station, bottom right label above it.
                assertEquals(1, pins.hit(PointF(50f * dp, 36f * dp)))
                assertEquals(2, pins.hit(PointF(202f * dp, 117f * dp)))
                for (id in 1..2) {
                    val y = if (id == 1) 36 else 117
                    val x = if (id == 1) 50 else 202
                    val lightInk = if (id == 1) night else !night
                    var contrast = 0
                    for (i in (x - 30) * dp until (x + 30) * dp) {
                        for (j in (y - 10) * dp until (y + 10) * dp) {
                            val red = image.getPixel(i, j) ushr 16 and 255
                            if (if (lightInk) red > 200 else red < 70) contrast++
                        }
                    }
                    assertTrue(contrast > 70 * dp * dp)
                }
                for (y in 0 until image.height) {
                    assertEquals(0, image.getPixel(0, y))
                    assertEquals(0, image.getPixel(image.width - 1, y))
                }
            } finally {
                image.recycle()
            }
        }
    }
}
