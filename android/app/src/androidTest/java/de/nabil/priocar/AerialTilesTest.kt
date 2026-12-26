package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import java.io.ByteArrayOutputStream
import okhttp3.Request
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class AerialTilesTest {
    @Test fun oneDetailSourceAboveWorldAndBelowStreets() {
        val input = """{"sources":{},"layers":[{"id":"footprints","paint":{}},
            {"id":"buildings","paint":{}},{"id":"street","paint":{}}]}"""
        for (night in listOf(false, true)) {
            val result = JSONObject(SatelliteStyle.apply(input, night))
            val sources = result.getJSONObject("sources")
            assertEquals(2, sources.length())
            val detail = sources.getJSONObject("orthophoto")
            assertEquals(256, detail.getInt("tileSize"))
            assertEquals(14, detail.getInt("minzoom"))
            assertEquals(18, detail.getInt("maxzoom"))
            assertEquals(AerialTile.TEMPLATE, detail.getJSONArray("tiles").getString(0))
            val layers = result.getJSONArray("layers")
            assertEquals("orbital", layers.getJSONObject(0).getString("id"))
            assertEquals("orthophoto", layers.getJSONObject(1).getString("id"))
            assertEquals(13, layers.getJSONObject(1).getInt("minzoom"))
            assertTrue(layers.getJSONObject(3).getJSONObject("paint").getDouble("fill-extrusion-opacity") < .5)
            assertEquals("street", layers.getJSONObject(4).getString("id"))
        }
    }

    private fun png(color: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(color)
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        bitmap.recycle()
        return out.toByteArray()
    }

    @Test fun preserveInteriorBytesAndLeaveUncoveredPixelsTransparent() {
        val left = AerialGrid.Piece("NI", 131072.0, listOf(floatArrayOf(0f,0f, 256f,0f, 256f,512f, 0f,512f)))
        val right = AerialGrid.Piece("HB", 131072.0, listOf(floatArrayOf(256f,0f, 512f,0f, 512f,512f, 256f,512f)))
        val red = png(Color.RED)
        assertTrue(AerialTiles.png(red))
        assertFalse(AerialTiles.png(red.copyOf(red.size - 1)))
        assertFalse(AerialTiles.png(red.clone().apply { this[18] = 4 }))
        assertSame(red, AerialTiles.mosaic(listOf(left.copy(paths = emptyList()) to red)))
        val blue = png(Color.BLUE)
        for (failed in listOf(true, false)) {
            val parts = mutableListOf(left to red)
            if (!failed) parts.add(right to blue)
            val bytes = requireNotNull(AerialTiles.mosaic(parts))
            val output = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            assertEquals(Color.RED, output.getPixel(255, 128))
            assertEquals(if (failed) Color.TRANSPARENT else Color.BLUE, output.getPixel(256, 128))
            output.recycle()
        }
        val request = Request.Builder().url("https://${AerialTile.HOST}/dop1/16/1/1.png").build()
        AerialTiles.reply(request, red, 123).use { assertEquals(123, it.cacheControl.maxAgeSeconds) }
        AerialTiles.reply(request).use {
            assertEquals(204, it.code)
            assertTrue(it.cacheControl.noStore)
        }
    }
}
