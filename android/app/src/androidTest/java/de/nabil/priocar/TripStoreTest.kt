package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class TripStoreTest {
    private fun fixture(block: (() -> TripStore) -> Unit) {
        val app = InstrumentationRegistry.getInstrumentation().targetContext
        val dir = File(app.noBackupFilesDir, "trips-test-" + UUID.randomUUID())
        check(dir.mkdir())
        try {
            block { TripStore(app, "${dir.name}/test.db") }
        } finally {
            dir.deleteRecursively()
        }
    }

    private fun row(i: Int) = mapOf("report" to "r$i", "sample" to "s$i")
    private fun open(rows: List<*> = emptyList<Any>(), enabled: Boolean = true) =
        mapOf("enabled" to enabled, "rows" to rows)
    private fun TripStore.state(rows: List<*> = emptyList<Any>(), enabled: Boolean = true) =
        request("open", open(rows, enabled)) as Map<*, *>
    private fun TripStore.page(key: Long? = null, samples: Boolean = false) =
        request(if (samples) "samples" else "page", key) as List<*>

    @Test fun everyTripSurvivesReopeningAndBothPagingDirections() = fixture { db ->
        val rows = List(2705) { row(it + 1) }
        db().use { store ->
            assertEquals(2705L, store.state(rows)["count"])
            assertEquals(2706L, store.request("append", mapOf("report" to "free")))
        }
        db().use { store ->
            val info = store.state(rows, enabled = false)
            assertEquals(true, info["enabled"])
            assertEquals(2706L, info["count"])
            var cursor: Long? = null
            var i = 2706L
            while (true) {
                val page = store.page(cursor)
                if (page.isEmpty()) break
                assertTrue(page.size <= 40)
                for (pair in page) {
                    assertEquals(listOf(i, if (i == 2706L) "free" else "r$i"), pair)
                    cursor = i--
                }
            }
            assertEquals(0L, i)
            while (true) {
                val page = store.page(i, samples = true)
                if (page.isEmpty()) break
                assertTrue(page.size <= 512)
                for (pair in page) {
                    i++
                    assertEquals(listOf(i, "s$i"), pair)
                }
            }
            assertEquals(2705L, i)
            assertEquals(true, store.request("rename", mapOf("id" to 2705, "report" to "my trip")))
            assertEquals(listOf(2705L, "my trip"), store.page(2706).first())
            assertEquals(listOf(2705L, "s2705"), store.page(2704, samples = true).single())
            assertEquals(true, store.request("remove", 271))
            assertEquals(false, store.request("remove", 271))
        }
        db().use { store ->
            assertEquals(2705L, store.state()["count"])
            store.request("clear", null)
        }
        db().use { store ->
            assertEquals(0L, store.state(rows)["count"])
            assertTrue(store.page().isEmpty())
            assertTrue(store.page(0, samples = true).isEmpty())
        }
    }

    @Test fun atomicImportAndOptOutAreDurableEvenWithLegacyRows() = fixture { db ->
        db().use { store ->
            try {
                store.state(listOf(row(1), mapOf("report" to 3)))
                fail("Bad import accepted")
            } catch (_: ClassCastException) {
                // Both the migration marker and the first insert must roll back.
            }
            assertEquals(1L, store.state(listOf(row(2)), enabled = false)["count"])
            assertEquals(listOf(listOf(1L, "r2")), store.page())
            assertEquals(true, store.request("checkpoint", "disabled"))
            try {
                store.request("append", row(4))
                fail("Disabled journal accepted new entries")
            } catch (_: IllegalStateException) {}
        }
        db().use { store ->
            val info = store.state()
            assertEquals(false, info["enabled"])
            assertEquals(1L, info["count"])
        }
    }

    @Test fun failedAppendMayOnlyDiscardItsOwnCheckpoint() = fixture { db ->
        db().use { store ->
            store.state()
            store.request("checkpoint", "partial")
            assertTrue(runCatching { store.request("append", emptyMap<String,String>()) }.isFailure)
            store.request("discard", "partial")
        }
        db().use { store ->
            assertEquals(0L, store.state()["count"])
            store.request("checkpoint", "new trip")
            store.request("discard", "partial")
        }
        db().use { store ->
            assertEquals(1L, store.state()["count"])
            assertEquals(listOf(listOf(1L, "new trip")), store.page())
        }
    }

    @Test fun onlyAnUnfinishedMeasurementIsRecoveredOnceAndNeverUsedAsSample() = fixture { db ->
        db().use { store ->
            store.state()
            store.request("checkpoint", "first")
            store.request("checkpoint", "last")
        }
        db().use { store ->
            assertEquals(1L, store.state()["count"])
            assertEquals(listOf(listOf(1L,"last")), store.page())
            assertTrue(store.page(0, samples = true).isEmpty())
            store.request("checkpoint", "part")
            store.request("append", row(2))
        }
        db().use { store ->
            assertEquals(2L, store.state()["count"])
            assertEquals(listOf(listOf(2L, "s2")), store.page(0, samples = true))
            store.request("checkpoint", "discard")
            store.request("enabled", false)
        }
        db().use { store ->
            assertEquals(2L, store.state()["count"])
            store.request("enabled", true)
            store.request("checkpoint", "discard")
            store.request("clear", null)
        }
        db().use { store -> assertEquals(0L, store.state()["count"]) }
    }
}
