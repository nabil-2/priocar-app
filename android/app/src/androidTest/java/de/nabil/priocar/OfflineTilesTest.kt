package de.nabil.priocar

import android.database.sqlite.SQLiteDatabase
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import java.util.zip.GZIPOutputStream

/** No remote requests or mutation of the installed map set. */
@RunWith(AndroidJUnit4::class)
class OfflineTilesTest {
    private val source = """{"tiles":["https://tiles.openfreemap.org/planet/test/{z}/{x}/{y}.pbf"]}"""
    private val tile = "14/8646/5295.pbf"

    private fun fixture(block: (File) -> Unit) {
        val root = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
        val dir = File(root, "tile-test-" + UUID.randomUUID())
        try { block(dir) } finally { dir.deleteRecursively() }
    }

    private fun zip(bytes: ByteArray): ByteArray = ByteArrayOutputStream().let { sink ->
        GZIPOutputStream(sink).use { it.write(bytes) }
        sink.toByteArray()
    }

    // One point at (2048,2048) or one horizontal segment around the tile
    // centre. Place the feature before its dictionaries and layer name.
    private fun layer(name: String, key: String, value: String, line: Boolean = false): ByteArray {
        fun field(tag: Int, bytes: ByteArray): ByteArray {
            require(bytes.size < 128)
            return byteArrayOf(tag.toByte(), bytes.size.toByte()) + bytes
        }
        val geometry = if (line) byteArrayOf(9, -64, 31, -128, 32, 10, -128, 1, 0)
            else byteArrayOf(9, -128, 32, -128, 32)
        val feature = field(18, byteArrayOf(0, 0)) +
            byteArrayOf(24, if (line) 2 else 1) + field(34, geometry)
        return field(26, field(18, feature) + field(26, key.toByteArray()) +
            field(34, field(10, value.toByteArray())) + field(10, name.toByteArray()) +
            byteArrayOf(120, 2))
    }

    private fun populate(dir: File, load: (String, Long) -> ByteArray,
                         progress: (Long, Long) -> Unit = { _, _ -> }) {
        OfflineTiles.populate(dir, 53.546, 9.986, 53.548, 9.988, false, load, progress)
    }

    @Test fun invalidRecordsDoNotHideOtherMapsOrTurnIntoPaths() {
        val valid = Download(UUID.randomUUID().toString(), "Hafen", MapBounds(53.54, 9.98, 53.55, 9.99),
            state = "downloading")
        val installed = valid.ready().copy(id = UUID.randomUUID().toString(),
            installed = UUID.randomUUID().toString(), updated = 123456L)
        val data = JSONArray().put(JSONObject(valid.asMap())).put("invalid")
            .put(JSONObject(valid.copy(id = UUID.randomUUID().toString(), staging = "../areas").asMap()))
            .put(JSONObject(installed.asMap()).put("north", 53.0))
            .put(JSONObject(installed.asMap())).put(JSONObject(valid.asMap()))
        var errors = 0
        assertEquals(listOf(valid.copy(state = "queued"), installed), readAreas(data.toString()) { errors++ })
        assertEquals(4, errors)
        assertTrue(readAreas("[{") { errors++ }.isEmpty())
        assertEquals(5, errors)
        assertEquals(emptyList<Download>(), readAreas("[]") { fail() })
    }

    @Test fun overlappingDownloadsPreferCurrentReleaseEvenWhenOldJobFinishesLater() = fixture { dir ->
        val old = File(dir, "old")
        val fresh = File(dir, "new")
        fun fill(folder: File, date: String) = populate(folder, { url, _ -> when {
            url.endsWith("/planet") -> zip(source.replace("/test/", "/${date}_080001_pt/").toByteArray())
            url.contains("/fonts/") -> zip(byteArrayOf(42))
            url.endsWith("/$tile") -> zip(layer("poi", "name", date))
            else -> byteArrayOf()
        } })
        fill(old, "20260101")
        fill(fresh, "20260202")
        val copies = listOf(old to 100L, fresh to 50L)
        assertArrayEquals(layer("poi", "name", "20260202"),
            OfflineTiles.localBytes(orderedAreas(copies), "planet/current/$tile"))
        File(old, "build-date").writeText("2026-02-02")
        assertEquals(old, orderedAreas(copies.reversed()).first())
        File(old, "build-date").writeText("invalid")
        assertEquals(fresh, orderedAreas(copies).first())
    }

    @Test fun resumeRetainsTheReleaseIndexesActualGeometryAndSuppliesNewReleaseRequests() = fixture { dir ->
        val data = layer("transportation_name", "name", "Mönckebergstraße", true) +
            layer("poi", "name:de", "Café Hafen") +
            layer("housenumber", "housenumber", "123")
        val large = ByteArray(1_100_000) { (it % 91).toByte() }
        var used = 0L
        val calls = mutableSetOf<String>()
        val load = { url: String, remaining: Long ->
            assertTrue("duplicate request", calls.add(url))
            assertEquals(50_000_000L - used, remaining)
            val bytes = when {
                url.endsWith("/planet") -> zip(source.toByteArray())
                url.contains("/fonts/") -> zip(byteArrayOf(42))
                url.endsWith("/planet/test/$tile") -> zip(data)
                url.endsWith("/planet/test/0/0/0.pbf") -> large
                else -> byteArrayOf()
            }
            used += bytes.size
            bytes
        }
        assertThrows(InterruptedException::class.java) {
            populate(dir, load) { _, _ -> if (calls.size == 14) throw InterruptedException() }
        }
        var done = -1L
        var total = -1L
        populate(dir, load) { current, end ->
            assertEquals(used, current)
            done = current
            total = end
        }
        assertEquals(28, calls.size)
        assertNull(OfflineTiles.sourceDate(dir))
        assertFalse(File(dir, "build-date").exists())
        assertEquals(done, total)
        populate(dir, load) // Nothing remains, including the zero-byte tiles.
        val areas = listOf(dir)
        assertArrayEquals(data, OfflineTiles.localBytes(areas, "planet/later/$tile"))
        assertArrayEquals(large, OfflineTiles.localBytes(areas, "planet/later/0/0/0.pbf"))
        assertArrayEquals(byteArrayOf(42),
            OfflineTiles.localBytes(areas, "fonts/Noto Sans Regular/0-255.pbf"))
        assertArrayEquals(source.toByteArray(), OfflineTiles.localBytes(areas, "planet"))
        assertNull(OfflineTiles.localBytes(areas, "planet/later/14/1/1.pbf"))
        val road = OfflineTiles.search(areas, "Moenckebergstr", 53.55, 9.99).single()
        assertEquals("Mönckebergstraße", road["name"])
        assertEquals(53.55, road["lat"] as Double, 0.01)
        assertEquals(9.99, road["lon"] as Double, 0.01)
        val poi = OfflineTiles.search(areas, "haf cafe", null, null).single()
        assertEquals("Café Hafen", poi["name"])
        assertTrue(OfflineTiles.search(areas, "123", null, null).isEmpty())
        assertTrue(OfflineTiles.search(areas, " -- * ", null, null).isEmpty())
        assertTrue(OfflineTiles.search(emptyList(), "cafe", null, null).isEmpty())
    }

    @Test fun nearbyLabelsCollapseButDistantNamesakesRemain() = fixture { dir ->
        populate(dir, { url, _ -> when {
            url.endsWith("/planet") -> source.toByteArray()
            url.contains("/fonts/") -> byteArrayOf(42)
            else -> byteArrayOf()
        } })
        SQLiteDatabase.openOrCreateDatabase(File(dir, "tiles.db"), null).use { db ->
            for (lat in listOf(53.551, 53.5516, 53.70)) {
                db.execSQL("INSERT INTO places VALUES ('bahnhof','Bahnhof',?,10,0)", arrayOf(lat))
            }
        }
        val matches = OfflineTiles.search(listOf(dir), "Bahnhof", 53.55, 10.0)
        assertEquals(listOf(53.551, 53.70), matches.map { it["lat"] })
    }

    @Test fun edgeTileDoesNotOfferUnroutableDestinationsOutsideTheArea() = fixture { dir ->
        val centre = layer("poi", "name", "Hotel Nord")
        OfflineTiles.populate(dir, 53.55, 9.99, 53.55001, 9.99001, false, { url, _ ->
            when {
                url.endsWith("/planet") -> source.toByteArray()
                url.endsWith(tile) -> centre
                else -> byteArrayOf(1)
            }
        }) { _, _ -> }
        assertArrayEquals(centre, OfflineTiles.localBytes(listOf(dir), "planet/test/$tile"))
        assertTrue(OfflineTiles.search(listOf(dir), "Hotel", null, null).isEmpty())
    }

    @Test fun malformedTileRollsBackItsPartialIndexOnly() = fixture { dir ->
        val first = layer("poi", "name", "Hotel Nord")
        assertThrows(IOException::class.java) {
            populate(dir, { url, _ ->
                when {
                    url.endsWith("/planet") -> source.toByteArray()
                    url.endsWith(tile) -> first + byteArrayOf(26, 10)
                    else -> byteArrayOf(1)
                }
            })
        }
        assertTrue(OfflineTiles.search(listOf(dir), "Hotel", null, null).isEmpty())
        populate(dir, { url, _ ->
            assertTrue(url.endsWith(tile))
            first
        })
        assertEquals(1, OfflineTiles.search(listOf(dir), "Hotel", null, null).size)
    }

    @Test fun savedDateFollowsPinnedReleaseThroughResumeAndIgnoresInvalidDates() = fixture { dir ->
        val dated = source.replace("/test/", "/20240229_080001_pt/")
        assertThrows(InterruptedException::class.java) {
            populate(dir, { url, _ ->
                assertTrue(url.endsWith("/planet"))
                zip(dated.toByteArray())
            }) { done, _ -> if (done > 0) throw InterruptedException() }
        }
        val stamp = File(dir, "build-date")
        assertFalse(stamp.exists())
        populate(dir, { url, _ ->
            if (url.contains("/fonts/")) byteArrayOf(42) else {
                assertTrue(url.contains("/20240229_080001_pt/"))
                byteArrayOf()
            }
        })
        assertEquals("2024-02-29", stamp.readText())
        assertTrue(stamp.delete())
        assertEquals("2024-02-29", OfflineTiles.sourceDate(dir))

        val other = File(dir, "other")
        populate(other, { url, _ ->
            when {
                url.endsWith("/planet") -> dated.replace("2024", "2025").toByteArray()
                url.contains("/fonts/") -> byteArrayOf(42)
                else -> byteArrayOf()
            }
        })
        assertNull(OfflineTiles.sourceDate(other))
        assertFalse(File(other, "build-date").exists())
    }

    @Test fun privateSelectionContinuesAcrossBothLimitsAndResumesWithoutDuplicates() = fixture { dir ->
        val calls = ConcurrentHashMap.newKeySet<String>()
        val used = AtomicLong(0)
        val large = ByteArray(1_000_000)
        val small = byteArrayOf(26, 0)
        val dated = source.replace("/test/", "/20260125_080001_pt/")
        val load = { url: String, _: Long ->
            assertTrue("duplicate URL", calls.add(url))
            val data = when {
                url.endsWith("/planet") -> zip(dated.toByteArray())
                url.contains("/fonts/") -> byteArrayOf(42)
                else -> {
                    assertTrue("unversioned request", url.contains("/planet/20260125_080001_pt/"))
                    if (calls.size <= 70) large else small
                }
            }
            used.addAndGet(data.size.toLong())
            data
        }
        fun run(progress: (Long, Long) -> Unit) =
            OfflineTiles.populate(dir, 53.2, 9.5, 53.9, 10.5, true, load, progress)
        assertThrows(InterruptedException::class.java) {
            run { done, _ -> if (done > 25_000_000L) throw InterruptedException() }
        }
        val checkpoint = used.get()
        var last = 0L
        var total = 0L
        run { done, estimate ->
            if (last == 0L) assertEquals(checkpoint, done)
            assertTrue(done in last..estimate)
            last = done
            total = estimate
        }
        assertEquals(3364, calls.size)
        assertTrue(last > 50_000_000L)
        assertEquals(used.get(), last)
        assertEquals(last, total)
        assertEquals("2026-01-25", OfflineTiles.sourceDate(dir))
        run { done, end -> assertEquals(used.get(), done); assertEquals(done, end) }
        assertArrayEquals(small, OfflineTiles.localBytes(listOf(dir), "planet/later/$tile"))
    }

    @Test fun standardModeRejectsBulkAndStopsAtTheActualWireLimit() = fixture { dir ->
        assertThrows(IllegalArgumentException::class.java) {
            OfflineTiles.populate(dir, 53.2, 9.5, 53.9, 10.5, false,
                { _, _ -> error("disallowed area") }) { _, _ -> }
        }
        var transfers = 0
        val large = ByteArray(8_000_000)
        assertThrows(IllegalArgumentException::class.java) {
            populate(dir, { url, _ ->
                transfers++
                if (url.endsWith("/planet")) source.toByteArray() else large
            })
        }
        assertEquals(8, transfers)
        assertThrows(IllegalArgumentException::class.java) {
            populate(dir, { _, _ -> error("oversize retried") })
        }
    }

    @Test fun retryAfterIsHonoredAcrossRestartsAndSuccessfulSiblingIsPreserved() = fixture { dir ->
        assertEquals(31_000L, OfflineTiles.retryAt("30", 1_000L))
        assertEquals(90_000L, OfflineTiles.retryAt("Thu, 01 Jan 1970 00:01:30 GMT", 1_000L))
        assertEquals(61_000L, OfflineTiles.retryAt(null, 1_000L))
        val seen = ConcurrentHashMap.newKeySet<String>()
        var first = true
        fun run() = OfflineTiles.populate(dir, 53.546, 9.986, 53.548, 9.988, true, { url, _ ->
            if (first && url.contains("Regular/0-255.pbf")) {
                throw OfflineTiles.RateLimited(System.currentTimeMillis() + 60_000)
            }
            assertTrue("downloaded twice", seen.add(url))
            when {
                url.endsWith("/planet") -> source.toByteArray()
                url.contains("/fonts/") -> byteArrayOf(42)
                else -> byteArrayOf()
            }
        }) { _, _ -> }
        assertThrows(OfflineTiles.RateLimited::class.java) { run() }
        assertEquals(2, seen.size)
        first = false
        assertThrows(OfflineTiles.RateLimited::class.java) { run() }
        assertTrue(File(dir, "retry-after").delete())
        run()
        assertEquals(28, seen.size)
    }

    @Test fun limitsAndInvalidOriginsAreRejectedBeforeAnyTileRequest() = fixture { dir ->
        assertTrue(OfflineTiles.estimate(53.546, 9.986, 53.548, 9.988) in 1..50_000_000L)
        assertThrows(IllegalArgumentException::class.java) {
            OfflineTiles.estimate(50.0, 5.0, 55.0, 15.0)
        }
        assertThrows(IllegalArgumentException::class.java) {
            OfflineTiles.estimate(53.0, 9.0, Double.NaN, 11.0)
        }
        assertThrows(IOException::class.java) {
            populate(dir, { url, _ ->
                assertTrue(url.endsWith("/planet"))
                source.replace("tiles.openfreemap.org", "other.invalid").toByteArray()
            })
        }
    }
}
