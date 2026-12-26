package de.nabil.priocar

import android.content.Context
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
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/** No remote requests, user keys or production storage. */
@RunWith(AndroidJUnit4::class)
class FuelPricesTest {
    private val app = InstrumentationRegistry.getInstrumentation().targetContext
    private val id = "test.fuel." + UUID.randomUUID()
    private val sample = UUID.randomUUID().toString()
    private val area = mapOf("lat" to 53.5, "lng" to 10.1, "rad" to 25.0)

    @Test fun encryptedCredentialSurvivesRestartReplacementAndDeletion() {
        val file = File(app.noBackupFilesDir, id)
        val store = FuelPrices.storage(id, id)
        try {
            assertNull(store.read(app))
            store.save(app, sample)
            assertFalse(file.readText(Charsets.ISO_8859_1).contains(sample))
            assertEquals(sample, FuelPrices.storage(id, id).read(app))
            for (bad in listOf("", sample.take(35), "$sample&x=y", "$sample\n",
                sample.replace("-", ""), sample.dropLast(1) + "x")) {
                assertTrue(runCatching { store.save(app, bad) }.exceptionOrNull() is IllegalArgumentException)
                assertEquals(sample, store.read(app))
            }
            val replacement = UUID.randomUUID().toString()
            store.save(app, replacement)
            assertEquals(replacement, store.read(app))
            file.writeBytes(file.readBytes().dropLast(1).toByteArray())
            assertTrue(runCatching { store.read(app) }.isFailure)
            store.clear(app)
            assertFalse(file.exists())
            assertNull(store.read(app))
        } finally {
            store.clear(app)
        }
    }

    @Test fun fixedEndpointNoRedirectsRetriesOrUserControlledQuery() {
        val url = FuelPrices.area(area)
        assertEquals("https", url.scheme)
        assertEquals("creativecommons.tankerkoenig.de", url.host)
        assertEquals(443, url.port)
        assertEquals("/json/list.php", url.encodedPath)
        assertEquals(setOf("lat", "lng", "rad", "type", "sort"), url.queryParameterNames)
        assertEquals("all", url.queryParameter("type"))
        assertEquals("dist", url.queryParameter("sort"))
        assertFalse(FuelPrices.network.retryOnConnectionFailure)
        assertFalse(FuelPrices.network.followRedirects)
        assertFalse(FuelPrices.network.followSslRedirects)
        assertTrue(FuelPrices.network.callTimeoutMillis in 1..12000)
        for (invalid in listOf("url" to "https://example.org/", "apikey" to sample, "rad" to 25.1,
            "rad" to 0.0, "rad" to Double.NaN, "lat" to -91, "lng" to Double.POSITIVE_INFINITY,
            "lat" to "53&extra=1")) {
            assertTrue(runCatching { FuelPrices.area(area + invalid) }.isFailure)
        }
    }

    @Test fun limitIsAtomicAndSurvivesReopeningAndBoot() {
        val pool = Executors.newFixedThreadPool(2)
        fun reserve(boot: Int, now: Long): Int = try {
            FuelPrices.reserve(app.getSharedPreferences(id, Context.MODE_PRIVATE), boot, now)
            0
        } catch (e: FuelPrices.Failure) {
            assertEquals("limit", e.code)
            checkNotNull(e.seconds)
        }
        try {
            val attempts = List(2) { pool.submit<Int> { reserve(7, 100000L) } }
            assertEquals(listOf(0, 60), attempts.map { it.get() }.sorted())
            assertEquals(1, reserve(7, 159999L))
            assertEquals(0, reserve(7, 160000L))
            assertEquals(30, reserve(8, 30000L))
            assertEquals(0, reserve(8, 60000L))
        } finally {
            pool.shutdownNow()
            app.deleteSharedPreferences(id)
        }
    }

    private fun read(code: Int, text: String): String = Response.Builder()
        .request(Request.Builder().url(FuelPrices.area(area)).build())
        .protocol(Protocol.HTTP_1_1).code(code).message("fixture").body(text.toResponseBody())
        .build().use { FuelPrices.read(it, sample) }

    @Test fun errorsCredentialsAndUnknownFieldsStayOffTheChannel() {
        fun rejected(expected: String, status: Int, text: String) {
            val error = runCatching { read(status, text) }.exceptionOrNull()
            assertEquals(expected, (error as? FuelPrices.Failure)?.code)
            assertFalse(error.toString().contains(sample))
        }
        rejected("response", 302, sample)
        rejected("invalid", 403, sample)
        rejected("limit", 429, sample)
        rejected("offline", 503, sample)
        rejected("response", 200, "x".repeat(1500001))
        rejected("response", 200, "not json")
        rejected("invalid", 200, """{"ok":false,"message":"invalid key $sample"}""")
        val base = """"ok":true,"data":"MTS-K","status":"ok""""
        rejected("response", 200, """{$base,"demo":true,"stations":[]}""")
        val escaped = sample.replace("-", "\\u002d")
        rejected("response", 200, """{$base,"stations":[{"name":"$escaped"}]}""")
        val text = read(200, """{$base,"stations":[{"name":"A","extra":"$sample","e5":false}]}""")
        assertFalse(text.contains(sample))
        val row = JSONObject(text).getJSONArray("stations").getJSONObject(0)
        assertEquals("A", row.getString("name"))
        assertFalse(row.getBoolean("e5"))
    }
}
