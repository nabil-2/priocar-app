package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.security.KeyStore
import java.util.UUID

/** Isolated synthetic credentials only. Never opens a real account or endpoint. */
@RunWith(AndroidJUnit4::class)
class TrafficKeyTest {
    private val app = InstrumentationRegistry.getInstrumentation().targetContext
    private val id = "test.traffic." + UUID.randomUUID()
    private val name = "$id.credential"
    private val file = File(app.noBackupFilesDir, name)
    private val traffic = TrafficKey.storage(id, name)
    private val sample = UUID.randomUUID().toString().replace("-", "")
    private val google = "AIza" + UUID.randomUUID().toString().take(35)

    @Test fun syntaxRejectsUrlsControlCharactersAndGoogleCredentials() {
        assertTrue(TrafficKey.valid(sample))
        assertTrue(TrafficKey.valid("a_9-" + "7".repeat(12)))
        assertTrue(TrafficKey.valid("t".repeat(128)))
        for (invalid in listOf("", "a".repeat(15), "b".repeat(129), google, google.take(21),
            "https://example.com/?key=$sample", "$sample&x=y", "$sample\r\nheader",
            "$sample\u0000", "$sample ", "$sample#fragment", "ö$sample")) {
            assertFalse(TrafficKey.valid(invalid))
        }
    }

    @Test fun restartReplacementAndDeletionPreserveTheSeparateGoogleFile() {
        val other = ProtectedKey("$id.google", "$id.google")
        try {
            assertNull(traffic.read(app))
            other.save(app, google)
            assertEquals(39L + 12 + 16, File(app.noBackupFilesDir, "$id.google").length())
            assertTrue(runCatching { other.save(app, sample) }.isFailure)
            traffic.save(app, sample)
            val first = file.readBytes()
            assertEquals(12 + sample.length + 16, first.size)
            assertFalse(String(first, Charsets.ISO_8859_1).contains(sample))
            assertEquals(sample, TrafficKey.storage(id, name).read(app))
            traffic.save(app, sample)
            assertFalse(first.contentEquals(file.readBytes()))
            val rejected = runCatching { traffic.save(app, google) }.exceptionOrNull()
            assertTrue(rejected is IllegalArgumentException)
            assertFalse(rejected.toString().contains(google))
            assertEquals(sample, traffic.read(app))
            for (length in listOf(16, 128)) {
                val value = sample.repeat(4).take(length)
                traffic.save(app, value)
                assertEquals(value, traffic.read(app))
            }
            traffic.clear(app)
            assertNull(traffic.read(app))
            assertFalse(file.exists())
            assertFalse(File(app.noBackupFilesDir, "$name.new").exists())
            assertFalse(KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.containsAlias(id))
            assertEquals(google, other.read(app))
        } finally {
            traffic.clear(app)
            other.clear(app)
        }
    }

    @Test fun corruptedOrOversizedCiphertextDoesNotLookLikeAnAbsentCredential() {
        try {
            traffic.save(app, sample)
            val original = file.readBytes()
            val damaged = original.copyOf()
            damaged[damaged.lastIndex] = (damaged.last().toInt() xor 1).toByte()
            for (bytes in listOf(damaged, original.copyOf(12), original.copyOf(5000))) {
                file.writeBytes(bytes)
                assertTrue(runCatching { traffic.read(app) }.isFailure)
            }
            traffic.save(app, sample)
            assertEquals(sample, traffic.read(app))
        } finally {
            traffic.clear(app)
        }
    }
}
