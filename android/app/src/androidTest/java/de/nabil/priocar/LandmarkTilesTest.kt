package de.nabil.priocar

import android.graphics.Rect
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.nio.ByteBuffer
import java.util.zip.GZIPOutputStream

@RunWith(AndroidJUnit4::class)
class LandmarkTilesTest {
    private val key = "14/8647/5295.pbf"

    // Also exercised on disposable APKs with one of the model packs removed.
    @Test fun styleUsesOnlyRenderableBuildingPacks() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val base = assets.open("road-style.json").bufferedReader().use { it.readText() }
        val prepared = CityLandmarks.prepare(base, assets)
        val defaultPack = if (BuildConfig.PRIOCAR_LITE) "tour" else "district"
        val expected = InstrumentationRegistry.getArguments().getString("landmarkPack", defaultPack)
        val enabled = CityLandmarks.coverage(assets) != null
        assertEquals(expected == "district", enabled)
        if (expected == "none") {
            assertEquals(base, prepared)
        } else {
            val cache = if (enabled) OfflineTiles.LANDMARK_CACHE else OfflineTiles.TOUR_CACHE
            assertTrue(prepared.contains("https://tiles.openfreemap.org/planet?$cache"))
            assertTrue(prepared.contains("""["!in","${'$'}id","""))
        }
    }

    @Test fun districtSpansPreserveCourtyardsNeighboursAndTileBuffers() {
        val buf = ByteBuffer.allocate(64)
        // Three rows, including one in the neighbour's tile buffer.
        listOf(-1, 2, 1, 2, 2, -3, 10, -3, 2, 7, 10, -3, 2, 7, 10)
            .forEach { buf.putShort(it.toShort()) }
        buf.flip()
        val rows = DistrictRows(buf)
        assertEquals(29, rows.overlap(Rect(-3, -5, 12, 3)))
        assertEquals(0, rows.overlap(Rect(2, 0, 7, 2)))
        assertEquals(0, rows.overlap(Rect(10, -1, 20, 2)))
        assertEquals(4, rows.overlap(Rect(1, 0, 8, 2)))
        assertEquals(2, rows.overlap(Rect(8, 1, 11, 2)))
        assertEquals(3, rows.overlap(Rect(-6, -1, 0, 0)))
    }

    @Test fun packagedDistrictDataCoversTheCityAndLeavesOtherCitiesAlone() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        if (BuildConfig.PRIOCAR_LITE) {
            assertNull(CityLandmarks.coverage(assets))
            assertTrue(assets.list("landmarks/region").isNullOrEmpty())
            assertTrue(assets.openFd("landmarks/hamburg.pc3").use { it.length > 0 })
            assertTrue(assets.open("landmarks/coverage.bin").use { it.read() >= 0 })
            return
        }
        val data = checkNotNull(CityLandmarks.coverage(assets))
        val masks = LandmarkTiles(byteArrayOf(0, 0).inputStream(), data)
        for (tile in listOf("14/8644/5293.pbf", "14/8643/5295.pbf", "14/8649/5292.pbf",
                "14/8646/5302.pbf", "14/8656/5299.pbf", "13/4322/2646.pbf")) {
            assertTrue(tile, tile in masks)
            val rows = checkNotNull(data[tile])
            assertSame(rows, data[tile])
            assertTrue(tile, rows.overlap(Rect(0, 0, 4096, 4096)) in 10000..15000000)
        }
        assertFalse("14/8800/5380.pbf" in masks)
        // Approx. 86 m centred on each of the four new gallery cameras.
        // No footprint in the old pack intersects any of these patches.
        for ((tile, x, y) in listOf(
            Triple("14/8648/5287.pbf", 1746, 1729), // Langenhorn
            Triple("14/8654/5291.pbf", 1242, 3781), // Rahlstedt
            Triple("14/8635/5293.pbf", 3966, 1866), // Rissen
            Triple("14/8646/5304.pbf", 301, 1512)   // Marmstorf
        )) {
            val rows = checkNotNull(data[tile])
            assertTrue(tile, rows.overlap(Rect(x - 120, y - 120, x + 120, y + 120)) in 300 until 240 * 240)
        }
        // Find an interior patch and a clear patch on an actual Hamburg tile.
        val rows = checkNotNull(data[key])
        fun patch(inside: Boolean): Pair<Int, Int> {
            for (y in 1..4000 step 19) for (x in 1..4000 step 19) {
                if (rows.overlap(Rect(x, y, x + 8, y + 8)) == (if (inside) 64 else 0)) return x to y
            }
            error("Missing test patch")
        }
        fun at(p: Pair<Int, Int>): ByteArray {
            val out = ByteArrayOutputStream()
            out.write(9)
            for (n in listOf(p.first, p.second)) {
                if (n < 64) out.write(2 * n)
                else {
                    out.write((2 * n and 127) or 128)
                    out.write(n ushr 6)
                }
            }
            out.write(square(0, 0, 8).drop(3).toByteArray())
            return out.toByteArray()
        }
        val covered = at(patch(true))
        val open = at(patch(false))
        val input = tile(feature(covered) + feature(open))
        assertSame(input, masks.apply(key, input, extended = false))
        val updated = masks.apply(key, input)
        assertArrayEquals(tile(feature(covered, true) + feature(open), true), updated)
        assertSame(updated, masks.apply(key, updated))
    }

    private fun mask(zoom: Int = 14): LandmarkTiles {
        val stream = ByteArrayOutputStream()
        // 30 × 30 mvt units, courtyard from (10,10) to (20,20).
        DataOutputStream(stream).use { out ->
            listOf(1, zoom, 8647, 5295, 2, 4, 0, 0, 30, 0, 30, 30, 0, 30,
                4, 10, 10, 20, 10, 20, 20, 10, 20).forEach(out::writeShort)
        }
        return LandmarkTiles(stream.toByteArray().inputStream())
    }

    private fun bytes(vararg values: Int): ByteArray = ByteArray(values.size) { values[it].toByte() }
    private fun field(tag: Int, data: ByteArray): ByteArray {
        require(data.size < 128)
        return bytes(tag, data.size) + data
    }

    private fun feature(geometry: ByteArray, hidden: Boolean = false): ByteArray {
        // Keep a multi-byte ID and an existing tag on the two halves.
        val properties = if (hidden) bytes(0, 0, 1, 1) else bytes(0, 0)
        return field(18, bytes(8, 172, 2, 24, 3) + field(18, properties) + field(34, geometry))
    }

    private fun tile(features: ByteArray, hidden: Boolean = false): ByteArray {
        val extra = if (hidden) field(26, "hide_3d".toByteArray()) + bytes(34, 2, 56, 1) else bytes()
        val building = bytes(120, 2) + field(10, "building".toByteArray()) + features +
            field(26, "colour".toByteArray()) + field(34, field(10, "red".toByteArray())) + extra
        val street = field(26, bytes(120, 2) + field(10, "transportation".toByteArray()))
        return street + field(26, building) + street
    }

    // MVT deltas refer to the end of the last ring, not its first point.
    private fun square(dx: Int, dy: Int, side: Int): ByteArray {
        fun encode(n: Int) = if (n >= 0) 2 * n else -2 * n - 1
        return bytes(9, encode(dx), encode(dy), 26, 2 * side, 0, 0, 2 * side, 2 * side - 1, 0, 15)
    }

    @Test fun splitGroupedPolygonsWithoutLosingTheirHolesOrNeighbouringBuildings() {
        val masks = mask()
        val hole = bytes(9, 2, 9, 26, 0, 6, 6, 0, 0, 5, 15)
        val a = square(2, 2, 6) + hole // ends at (6,3)
        val b = square(7, 10, 4) // in courtyard, ends at (13,17)
        val c = square(10, 4, 6) // covered again, ends at (23,27)
        val d = square(4, -26, 9) // mostly outside
        val source = tile(feature(a + b + c + d))
        val expected = tile(feature(square(13, 13, 4) + square(14, -16, 9)) +
            feature(a + square(17, 18, 6), true), true)
        val actual = masks.apply(key, source)
        assertArrayEquals(expected, actual)
        assertSame(actual, masks.apply(key, actual))
        assertSame(source, masks.apply("14/1/1.pbf", source))
    }

    @Test fun lowDetailParentCannotExtrudeAnUnmeasuredBlockAcrossTheModel() {
        val parent = mask(13)
        val coarse = "13/8647/5295.pbf"
        // A merged block overlaps 10 × 30 units but continues far past the model.
        // A separate neighbour touches only its boundary. Both share one ID.
        val merged = square(20, 0, 40)
        val adjacent = square(10, -38, 6)
        fun bare(rings: ByteArray) = field(18, bytes(8, 172, 2, 24, 3) + field(34, rings))
        val source = tile(bare(merged + adjacent))
        val visible = field(18, bytes(8, 172, 2, 24, 3, 18, 0) + field(34, square(30, 2, 6)))
        val flat = field(18, bytes(8, 172, 2, 24, 3, 18, 2, 1, 1) + field(34, merged))
        val result = parent.apply(coarse, source)
        assertArrayEquals(tile(visible + flat, true), result)
        assertSame(result, parent.apply(coarse, result))
        // Preserve the detailed tile and any already measured parts.
        assertSame(source, mask().apply(key, source))
        val tagged = tile(feature(merged + adjacent))
        assertSame(tagged, parent.apply(coarse, tagged))
    }

    @Test fun compressedResponsesAndOfflineBytesUseTheSameGeometry() {
        val masks = lazy { mask() }
        val template = "https://tiles.openfreemap.org/planet/test/{z}/{x}/{y}.pbf"
        val meta = """{"tiles":["$template"]}""".toByteArray()
        val path = "planet/test/$key"
        val source = tile(feature(square(2, 2, 6)))
        val expected = tile(feature(square(2, 2, 6), true), true)
        val compressed = ByteArrayOutputStream().apply {
            GZIPOutputStream(this).use { it.write(source) }
        }.toByteArray()
        fun response(bytes: ByteArray): Response = Response.Builder()
            .protocol(Protocol.HTTP_1_1).code(200).message("OK")
            .request(Request.Builder().url("https://tiles.openfreemap.org/$path").build())
            .body(bytes.toResponseBody()).build()
        OfflineTiles.landmarkResponse("planet", response(meta), masks).use {
            val templateInApp = JSONObject(it.body!!.string()).getJSONArray("tiles").getString(0)
            assertEquals("$template?${OfflineTiles.LANDMARK_CACHE}", templateInApp)
        }
        assertFalse(masks.isInitialized())
        for (data in listOf(source, compressed)) {
            OfflineTiles.landmarkResponse(path, response(data), masks).use {
                assertArrayEquals(expected, it.body!!.bytes())
            }
        }
        // Return the intact original if an older archive has a different format.
        val malformed = bytes(26, 33, 1)
        val original = response(malformed)
        OfflineTiles.landmarkResponse(path, original, masks).use {
            assertSame(original, it)
            assertArrayEquals(malformed, it.body!!.bytes())
        }
    }

    @Test fun realMaskCoversTheHamburgOfficeDistrict() {
        val masks = LandmarkTiles(InstrumentationRegistry.getInstrumentation()
            .targetContext.assets.open("landmarks/coverage.bin"))
        assertTrue(key in masks)
        assertTrue("13/4323/2647.pbf" in masks)
        assertFalse("14/1/1.pbf" in masks)
    }
}
