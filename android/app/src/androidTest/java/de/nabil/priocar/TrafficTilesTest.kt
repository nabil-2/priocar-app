package de.nabil.priocar

import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class TrafficTilesTest {
    private val host = "https://traffic.priocar.invalid"
    private val request = Request.Builder().url("$host/12/2044/1360.png").build()

    @Test fun tilesAreLocalPlaceholdersAboveRoadsBelowRoutes() {
        val style = """{"sources":{},"layers":[{"id":"street"},{"id":"route-border"},{"id":"route"}]}"""
        val day = TomTomFlow.apply(style, false)
        val night = TomTomFlow.apply(style, true)
        val json = JSONObject(day)
        val layers = json.getJSONArray("layers")
        assertEquals(4, layers.length())
        assertEquals("street", layers.getJSONObject(0).getString("id"))
        assertEquals("route-border", layers.getJSONObject(2).getString("id"))
        val overlay = layers.getJSONObject(1)
        assertEquals("raster", overlay.getString("type"))
        val source = json.getJSONObject("sources").getJSONObject(overlay.getString("source"))
        assertEquals("$host/{z}/{x}/{y}.png", source.getJSONArray("tiles").getString(0))
        assertEquals(512, source.getInt("tileSize"))
        assertTrue(source.getBoolean("volatile"))
        assertTrue(source.getString("attribution").contains("TomTom"))
        assertFalse(day.contains("api.tomtom.com"))
        assertFalse(day.contains("key="))
        assertEquals(day, TomTomFlow.apply(day, false))
        val light = overlay.getJSONObject("paint").getDouble("raster-opacity")
        val dark = JSONObject(night).getJSONArray("layers").getJSONObject(1)
            .getJSONObject("paint").getDouble("raster-opacity")
        assertTrue(dark > 0 && dark < light)
    }

    @Test fun refreshingTheRasterPreservesDotsLampsAndRoutesAboveTraffic() {
        for (lamps in listOf(false, true)) for (dots in listOf(false, true))
            for (alternatives in listOf(false, true)) {
                val order = mutableListOf("street", "tomtom-flow")
                if (lamps) order.add("night-lamps")
                if (dots) order.add("access-dots")
                if (alternatives) order.add("alternatives")
                order.addAll(listOf("pavement-route-border", "buildings", "route-border", "road-names"))
                val refreshed = order.toMutableList()
                refreshed.remove("tomtom-flow")
                val anchor = TomTomFlow.refreshAnchor(refreshed::contains)
                refreshed.add(refreshed.indexOf(anchor), "tomtom-flow")
                assertEquals(order, refreshed)
            }
    }

    @Test fun onlyAcceptExactHttpsAndInRangeCoordinates() {
        assertEquals("12/2044/1360.png", TomTomFlow.tile(request.url))
        assertEquals("9/0/511.png", TomTomFlow.tile("$host/9/0/511.png".toHttpUrl()))
        assertEquals("17/131071/0.png", TomTomFlow.tile("$host/17/131071/0.png".toHttpUrl()))
        for (invalid in listOf(
            "http://traffic.priocar.invalid/9/0/1.png", "$host:8443/9/0/1.png", "$host.example/9/0/1.png",
            "$host/8/0/0.png", "$host/18/0/0.png", "$host/9/512/1.png", "$host/9/1/512.png",
            "$host/9/01/2.png", "$host/9/0/1.png?key=test", "$host/9/0/1.png#x",
            "$host/9/0/1.jpg", "$host/9/0/%31.png", "$host/9/0/9999999999999.png"
        )) assertNull(invalid, TomTomFlow.tile(invalid.toHttpUrl()))
    }

    @Test fun responseExposesOnlyLocalAddressAndValidImage() {
        val png = ByteArrayOutputStream().apply {
            Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888)
                .compress(Bitmap.CompressFormat.PNG, 100, this)
        }.toByteArray()
        assertTrue(TomTomFlow.png(png))
        assertFalse(TomTomFlow.png(png.copyOf(20)))
        assertFalse(TomTomFlow.png(png.clone().apply { this[18] = 1 }))
        assertFalse(TomTomFlow.png("backend error".toByteArray()))
        TomTomFlow.reply(request, png).use {
            assertEquals(200, it.code)
            assertEquals(request.url, it.request.url)
            assertTrue(it.cacheControl.noStore)
            assertEquals(0, it.cacheControl.maxAgeSeconds)
            assertNull(it.networkResponse)
            assertNull(it.priorResponse)
            assertEquals("image/png", it.header("Content-Type"))
            assertArrayEquals(png, it.body!!.bytes())
        }
        TomTomFlow.reply(request).use {
            assertEquals(204, it.code)
            assertEquals(0, it.body!!.bytes().size)
            assertTrue(it.cacheControl.noStore)
        }
    }

    @Test fun rejectionQuotaAndOfflineRemainDistinct() {
        assertEquals("key", TomTomFlow.failure(403))
        assertEquals("quota", TomTomFlow.failure(429))
        assertEquals("offline", TomTomFlow.failure(503))
        assertNull(TomTomFlow.failure(200))
        TomTomFlow.reply(request).use { local ->
            fun retry(value: String) = TomTomFlow.retryDelay(
                local.newBuilder().header("Retry-After", value).build(), 0)
            assertEquals(120_000L, retry("120"))
            assertEquals(300_000L, retry("Thu, 01 Jan 1970 00:05:00 GMT"))
            assertEquals(0L, retry("not-a-date"))
        }
    }
}
