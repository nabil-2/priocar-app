package de.nabil.priocar

import android.database.sqlite.SQLiteException
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.nio.charset.CharacterCodingException
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class LearningStoreTest {
    // Use a fresh directory, even if the installed app already has a learning database.
    private fun fixture(block: (() -> LearningStore) -> Unit) {
        val app = InstrumentationRegistry.getInstrumentation().targetContext
        val dir = File(app.noBackupFilesDir, "learning-test-" + UUID.randomUUID())
        check(dir.mkdir())
        try {
            block { LearningStore(app, "${dir.name}/test.db") }
        } finally {
            dir.deleteRecursively()
        }
    }

    private fun row(day: Long, id: String = "fixture", value: Double = 3.25) =
        listOf<Any?>(id, "signal", "in", "out", 4, 0, 1, day, value, null, null)

    private fun options(vararg rows: List<*>, enabled: Boolean = true) =
        mapOf("enabled" to enabled, "rows" to rows.toList())

    @Suppress("UNCHECKED_CAST")
    private fun LearningStore.readPage(after: Number = 0) =
        request("page", after) as List<List<Any?>>

    @Test fun failedImportRollsBackAndSubsequentOpensNeverRestoreDeletedSamples() = fixture { db ->
        val migration = options(row(1), row(2), row(3))
        db().use { store ->
            store.writableDatabase.execSQL("""
                CREATE TRIGGER reject_second BEFORE INSERT ON samples
                WHEN NEW.day=2 BEGIN SELECT RAISE(ABORT, 'fixture'); END
            """.trimIndent())
            assertThrows(SQLiteException::class.java) { store.request("open", migration) }
            assertTrue(store.readPage().isEmpty())
            store.writableDatabase.execSQL("DROP TRIGGER reject_second")
        }
        db().use { store ->
            assertEquals(true, store.request("open", migration))
            assertEquals(listOf(1L, 2L, 3L), store.readPage().map { it[8] })
            assertNull(store.request("enabled", false))
            assertNull(store.request("clear", null))
        }
        db().use { store ->
            assertEquals(false, store.request("open", migration))
            assertTrue(store.readPage().isEmpty())
            assertNull(store.request("enabled", true))
            assertEquals(true, store.request("open", options(row(4), enabled = false)))
            assertTrue(store.readPage().isEmpty())
        }
    }

    @Test fun orderedPagesKeepYearsOfDataAcrossReopenAndSelectiveDeletion() = fixture { db ->
        val rows = List(2305) { row(it.toLong() + 1, if (it % 2 == 0) "x'?" else "other") }
        db().use { store ->
            assertEquals(true, store.request("open", mapOf("enabled" to true, "rows" to rows.take(1900))))
            assertNull(store.request("append", rows.drop(1900)))
            assertNull(store.request("append", rows))
        }
        db().use { store ->
            assertEquals(true, store.request("open", options(row(9000), enabled = false)))
            var last = 0L
            var count = 0
            while (true) {
                val batch = store.readPage(last)
                if (batch.isEmpty()) break
                assertEquals(minOf(512, rows.size - count), batch.size)
                for (entry in batch) {
                    val cursor = entry.first() as Long
                    assertTrue(cursor > last)
                    last = cursor
                    assertEquals(rows[count++], entry.drop(1))
                }
            }
            assertEquals(rows.size, count)
            assertNull(store.request("clear", "x'?"))
            assertEquals(true, store.request("open", options(*rows.toTypedArray())))
            assertTrue(store.readPage().all { it[1] == "other" })
            assertNull(store.request("append", listOf(row(1, "x'?"))))
            assertEquals(row(1, "x'?"), store.readPage(last).single().drop(1))
            assertNull(store.request("clear", "other"))
            assertEquals(1, store.readPage().size)
        }
    }

    @Test fun learningDocumentsUseStrictUtf8AndCountBytesEvenForUnknownLength() {
        val document = LearningDocument(limit = 6)
        val text = "ößü"
        val bytes = document.encode(text)
        assertEquals(6, bytes.size)
        assertEquals(text, document.read(bytes.inputStream()))
        assertThrows(LearningDocument.TooLarge::class.java) { document.encode(text + "x") }
        assertThrows(LearningDocument.TooLarge::class.java) {
            document.read((bytes + 0.toByte()).inputStream())
        }
        assertThrows(CharacterCodingException::class.java) {
            document.read(bytes.copyOf(5).inputStream())
        }
    }

    @Test fun mergePreservesExistingRowsAndSettingsAndCountsOnlyNewSamples() = fixture { db ->
        val existing = row(10)
        val fresh = row(11).toMutableList().apply { set(9, -1.5); set(10, 72) }
        val batch = listOf(row(10, value = 99.0), fresh, row(11), row(12), row(4))
        db().use { store ->
            assertEquals(false, store.request("open", options(existing, enabled = false)))
            assertEquals(3, store.request("merge", batch))
            assertEquals(0, store.request("merge", batch))
            assertEquals(0, store.request("merge", emptyList<Any>()))
            assertThrows(IllegalArgumentException::class.java) {
                store.request("merge", listOf(row(13), row(14, value = Double.NaN)))
            }
            // Only a pre-existing row trips the trigger. Failure comes
            // after DELETE, while the combined history is being reordered.
            store.writableDatabase.execSQL("""
                CREATE TRIGGER reject_merge BEFORE INSERT ON samples
                WHEN NEW.day=10 BEGIN SELECT RAISE(ABORT, 'fixture'); END
            """.trimIndent())
            assertThrows(SQLiteException::class.java) {
                store.request("merge", listOf(row(13), row(14)))
            }
        }
        db().use { store ->
            assertEquals(false, store.request("open", options()))
            assertEquals(listOf(row(4), existing, fresh, row(12)), store.readPage().map { it.drop(1) })
        }
    }

    @Test fun redStopDistancesRoundTripWithoutChangingLegacyBuckets() = fixture { db ->
        val passage = row(10).toMutableList().apply { set(5, 2); set(6, 0) }
        val stop = passage.toMutableList().apply { set(5, 3); set(8, 41.5); set(9, 8.5) }
        val old = row(8)
        db().use { store ->
            assertEquals(true, store.request("open", options(passage)))
            assertNull(store.request("append", listOf(stop)))
            assertEquals(1, store.request("merge", listOf(stop, old)))
            for ((column, value) in listOf(6 to 1, 8 to 0, 8 to 251, 9 to -1, 9 to 61, 10 to 99)) {
                assertThrows(IllegalArgumentException::class.java) {
                    store.request("append", listOf(stop.toMutableList().apply { set(column, value) }))
                }
            }
        }
        db().use { store ->
            assertEquals(listOf(old, passage, stop), store.readPage().map { it.drop(1) })
            assertNull(store.request("clear", "fixture"))
            assertTrue(store.readPage().isEmpty())
        }
    }

    @Test fun bucketIdentityNullFieldsAndMalformedBatches() = fixture { db ->
        db().use { store ->
            val sample = row(10).toMutableList().apply { set(9, -1.5); set(10, 72) }
            val bad = row(12, value = Double.NaN)
            assertEquals(true, store.request("open", options(sample, bad, row(10, value = 2.0))))
            assertEquals(sample, store.readPage().single().drop(1))
            val variants = listOf<Any?>("two", "other", "left", "right", 17, 1, 2, 11L)
                .mapIndexed { index, value -> row(10).toMutableList().apply { set(index, value) } }
            assertNull(store.request("append", variants))
            assertEquals(variants, store.readPage().drop(1).map { it.drop(1) })
            assertThrows(IllegalArgumentException::class.java) {
                store.request("append", listOf(row(15), bad))
            }
            assertEquals(9, store.readPage().size)
            assertThrows(IllegalArgumentException::class.java) { store.request("clear", false) }
            assertThrows(IllegalArgumentException::class.java) { store.request("page", -1) }
            assertEquals(9, store.readPage().size)
        }
    }
}
