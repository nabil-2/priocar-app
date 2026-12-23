package de.nabil.priocar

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
import java.util.zip.GZIPOutputStream

@RunWith(AndroidJUnit4::class)
class LandmarkTilesTest {
    private val key = "14/8647/5295.pbf"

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
