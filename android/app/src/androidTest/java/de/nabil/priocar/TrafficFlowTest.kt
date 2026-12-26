package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.net.SocketTimeoutException
import java.net.URLDecoder
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import java.time.Instant
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TrafficFlowTest {
    private val now = Instant.parse("2026-12-23T05:53:00Z").toEpochMilli()
    private val city = TrafficFlow.request(53.55, 10.0, 15.0)!!

    @Test fun linesAreAboveRoadsButBelowGuidanceAndNamesInBothMapStyles() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        val base = assets.open("road-style.json").bufferedReader().use { it.readText() }
        for (night in listOf(false, true)) for (map in listOf(base, SatelliteStyle.apply(base, night))) {
            val combined = TrafficFlow.apply(map, night)
            assertEquals(combined, TrafficFlow.apply(combined, night))
            val json = JSONObject(combined)
            val source = json.getJSONObject("sources").getJSONObject("traffic-flow")
            assertEquals("geojson", source.getString("type"))
            assertEquals(0, source.getJSONObject("data").getJSONArray("features").length())
            val layers = json.getJSONArray("layers")
            val order = (0 until layers.length()).map { layers.getJSONObject(it).getString("id") }
            val traffic = order.indexOf("traffic-flow")
            assertTrue(traffic > order.indexOf("street"))
            assertTrue(traffic < order.indexOf("route-border"))
            assertTrue(traffic < order.indexOf("road-names"))
            assertEquals(1, order.count { it == "traffic-flow" })
        }
    }

    @Test fun requestsAreRegionalAndUseCoarseBounds() {
        assertEquals(city, TrafficFlow.request(53.5501, 10.00001, 17.0))
        assertTrue(city.contains("bbox="))
        assertFalse(city.contains("53.5501"))
        assertTrue(TrafficFlow.request(53.55, 10.0, 11.0)!!.contains("strassenklasse"))
        assertNull(TrafficFlow.request(53.55, 10.0, 7.0))
        assertNull(TrafficFlow.request(Double.NaN, 10.0, 15.0))
        assertNull(TrafficFlow.request(0.0, 0.0, 16.0))
    }

    @Test fun unsupportedOriginsFinishWithoutSubscribingToAFeed() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            for ((lat, lon) in listOf(0.0 to 0.0, Double.NaN to 10.0, 53.55 to Double.NaN)) {
                var delivered = 0
                TrafficFlow.roadFlow(this, lat, lon) {
                    delivered++
                    assertNull(it)
                }
                assertEquals(1, delivered)
            }
        }
    }

    @Test fun hamburgOutageUsesTheSameRoundedViewportAndRoadClassesOnly() {
        for (code in listOf(200, 400, 401, 403, 429, 500)) {
            assertFalse(TrafficFlow.mayRetry(code, false))
        }
        val cologne = checkNotNull(TrafficFlow.request(50.94, 6.96, 13.0))
        assertNull(TrafficFlow.hamburgBackup(cologne))
        val local = checkNotNull(TrafficFlow.hamburgBackup(city))
        assertTrue(local.startsWith("https://geodienste.hamburg.de/wfs_hh_verkehrslage?"))
        assertTrue(local.contains("count=5000&bbox=" + city.substringAfter("bbox=").substringBefore('&') + ",CRS:84"))
        assertNull(TrafficFlow.hamburgBackup(local))
        val main = checkNotNull(TrafficFlow.request(53.55, 10.0, 11.0))
        val wide = checkNotNull(TrafficFlow.hamburgBackup(main))
        val filter = URLDecoder.decode(wide.substringAfter("&FILTER="), "UTF-8")
        val (w,s,e,n) = main.substringAfter("bbox=").substringBefore('&').split(',')
        assertTrue(filter.contains("<gml:lowerCorner>$w $s</gml:lowerCorner>"))
        assertTrue(filter.contains("<gml:upperCorner>$e $n</gml:upperCorner>"))
        assertTrue(filter.contains("<Literal>Autobahn</Literal>"))
        assertTrue(filter.contains("<Literal>Hauptverkehrsstraße</Literal>"))
    }

    @Test fun noRetryOnRateLimitsOrPermissionErrorsAndOnlyOneFallbackForHamburg() {
        for (code in listOf(401, 403, 429, 301, 404)) {
            assertFalse(TrafficFlow.mayRetry(code, true))
        }
        assertFalse(TrafficFlow.mayRetry(200, false))
        assertTrue(TrafficFlow.mayRetry(null, true))
        assertTrue(TrafficFlow.mayRetry(200, true))
        assertTrue(TrafficFlow.mayRetry(503, false))
        val reserved = requireNotNull(TrafficFlow.hamburgBackup(city))
        assertNull(TrafficFlow.hamburgBackup(reserved))
    }

    @Test fun transportFailsOverOnceDecodesBothFreshnessFormatsAndRespectsLimits() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val primary = "api.hamburg.de"
        val backup = "geodienste.hamburg.de"
        val pool = OkHttpClient()
        fun run(first: Int, expected: List<String>, wfs: Boolean = false, second: Int = 200) {
            val tried = mutableListOf<String>()
            val changed = mutableListOf<Boolean>()
            var result: TrafficFlow.Snapshot? = null
            val latch = CountDownLatch(1)
            val client = pool.newBuilder().addInterceptor { chain ->
                val request = chain.request()
                tried.add(request.url.host)
                val code = if (tried.size == 1) first else second
                if (code == 0) throw SocketTimeoutException()
                val utc = Instant.now()
                val observed = utc.minusSeconds(if (code == -1) 3_600L else 60L)
                val body = if (code == -2) "incomplete" else
                    """{"type":"FeatureCollection","features":[{"geometry":{"type":"LineString",
                       "coordinates":[[10,53.51],[10.01,53.52]]},"properties":{"zustandsklasse":"dicht",
                       "zeitstempel_utc":"$observed"}}]}"""
                Response.Builder().request(request).protocol(Protocol.HTTP_1_1)
                    .message("test").code(if (code < 0) 200 else code)
                    .header("Date", DateTimeFormatter.RFC_1123_DATE_TIME.format(utc.atZone(ZoneOffset.UTC)))
                    .body(body.toResponseBody()).build()
            }.build()
            instrumentation.runOnMainSync {
                TrafficFlow.Delivery(city, wfs, client, { changed.add(it) }) {
                    result = it
                    latch.countDown()
                }.start()
            }
            assertTrue(latch.await(10, TimeUnit.SECONDS))
            assertEquals(expected, tried)
            assertEquals(if (expected.size > 1) listOf(!wfs) else emptyList<Boolean>(), changed)
            if (first == 200 || tried.size == 2 && second == 200) {
                assertEquals(1, result?.observations)
                assertEquals("Hamburg", result?.source)
            } else if (first == -1) assertTrue(result?.oldReadings == true)
            else assertNull(result)
        }
        run(200, listOf(primary))
        for (error in listOf(0, -1, -2, 502, 503, 504)) run(error, listOf(primary, backup))
        run(503, listOf(backup, primary), wfs = true)
        run(503, listOf(primary, backup), second = 503)
        run(-1, listOf(primary, backup), second = 503)
        for (error in listOf(301, 401, 403, 429)) run(error, listOf(primary))
    }

    @Test fun coverageFailureNoDataAndAgingMeasurementsAreDistinct() {
        fun state(value: TrafficFlow.Snapshot? = null, at: Long = now, failed: Boolean = false,
                  supported: Boolean = true, zoomed: Boolean = false) =
            TrafficFlow.status(value, at, failed, supported, zoomed)
        assertEquals("zoom", state(supported = false, zoomed = true).state)
        assertEquals("region", state(supported = false).state)
        assertEquals("loading", state().state)
        assertEquals("unavailable", state(failed = true).state)
        fun observations(utc: String) = TrafficFlow.decode(city,
            """{"type":"FeatureCollection","features":[{"geometry":{"type":"LineString","coordinates":[[10,53.51],[10.01,53.52]]},
                "properties":{"zustandsklasse":"dicht","zeitstempel_utc":"2026-12-23T$utc"}}]}""", now, now)
        val empty = TrafficFlow.decode(city, """{"type":"FeatureCollection","features":[]}""", now, now)
        assertEquals("empty", state(empty).state)
        assertEquals("old", state(observations("05:10:00")).state)
        val report = observations("05:50:00Z")
        assertEquals("ready", state(report).state)
        assertEquals("Hamburg", state(report).area)
        assertEquals(1, state(report).count)
        assertEquals(now - 180000, state(report).measured)
        assertEquals("cached", state(report, failed = true).state)
        assertEquals("unavailable", state(report, report.expires, true).state)
        assertEquals(0, state(report, report.expires, true).count)
        assertEquals("region", state(report, supported = false).state)
    }

    private fun codes(result: TrafficFlow.Snapshot): List<Int> {
        val data = JSONObject(result.geoJson).getJSONArray("features")
        return (0 until data.length()).map { data.getJSONObject(it).getJSONObject("properties").getInt("flow") }
    }

    @Test fun hamburgUsesTheActualUtcMeasurementAndNeverPaintsStaleOrUnknownSegments() {
        fun line(state: String, utc: String = "05:50:00") = """{"geometry":{"type":"LineString",
            "coordinates":[[9.99510409,53.53997983],[9.99637765,53.54018208]]},
            "properties":{"zustandsklasse":"$state","zeitstempel":"2026-12-23T06:50:00Z",
            "zeitstempel_utc":"2026-12-23 $utc"}}"""
        val rows = listOf(line("fliessend"), line("dicht"), line("zäh"), line("gestaut"),
            line("unbekannt"), line("dicht", "05:41:00"), line("zäh", "06:50:00"), line("zäh", "invalid"))
        val raw = """{"type":"FeatureCollection","features":[${rows.joinToString(",")}]}"""
        val snapshot = TrafficFlow.decode(city, raw, now, now)
        assertEquals(listOf(1, 2, 3, 4), codes(snapshot))
        val sections = snapshot.roadFlow(now)
        assertEquals(listOf(0, 1, 1, 2), sections.map { it["level"] })
        for (section in sections) {
            assertEquals("Hamburg", section["source"])
            assertEquals(now - 180_000, section["noticedAt"])
            assertEquals(snapshot.expires, section["expiresAt"])
            assertEquals(false, section["directed"])
            assertArrayEquals(doubleArrayOf(53.53997983, 9.99510409, 53.54018208, 9.99637765),
                section["points"] as DoubleArray, .00000001)
        }
        assertSame(sections, snapshot.roadFlow(snapshot.expires - 1))
        assertTrue(snapshot.roadFlow(snapshot.expires).isEmpty())
        // WFS uses an ISO T separator, while the datasets API uses a space.
        val iso = raw.replace("2026-12-23 ", "2026-12-23T")
        assertEquals(snapshot, TrafficFlow.decode(city, iso, now, now))
        assertTrue(snapshot.refreshAt in (now + 1) until snapshot.expires)
        val later = now + 9 * 60_000
        assertEquals(later, snapshot.expires)
        assertTrue(codes(TrafficFlow.decode(city, raw, later, later)).isEmpty())
    }

    @Test fun cologneKeepsSeparatePathsAndSkipsMissingSensorsAndEventOnlyRows() {
        val url = TrafficFlow.request(50.94, 6.96, 13.0)!!
        val rows = listOf(0, 1, 2, 16, 32).joinToString(",") { code ->
            """{"attributes":{"auslastung":$code},"geometry":{"paths":[
                [[6.94,50.96],[6.94,50.97]],[[6.95,50.96],[6.95,50.97]],[[6.95,50.96],[0,0]]]}}"""
        }
        val raw = """{"geometryType":"esriGeometryPolyline","spatialReference":{"wkid":4258},"features":[$rows]}"""
        val result = TrafficFlow.decode(url, raw, now, now)
        assertEquals(listOf(1, 1, 3, 3, 4, 4), codes(result))
        assertEquals(listOf(0, 0, 1, 1, 2, 2), result.roadFlow(now).map { it["level"] })
        assertTrue(result.roadFlow(now).all { it["source"] == "Köln" && it["noticedAt"] == now })
        assertEquals(now + 600_000, result.expires)
        assertTrue(runCatching { TrafficFlow.decode(url, raw, now, now - 900_000) }.isFailure)
    }

    @Test fun repeatedPointsAndInvalidLinesCannotContributeToTheEstimate() {
        val url = checkNotNull(TrafficFlow.request(50.94, 6.96, 13.0))
        val raw = """{"geometryType":"esriGeometryPolyline","spatialReference":{"wkid":4258},
            "features":[{"attributes":{"auslastung":2},"geometry":{"paths":[
                [[6.94,50.96],[6.94,50.96]], [[6.94,50.96],[0,0]], [[6.94,50.96]] ]}}]}"""
        assertTrue(TrafficFlow.decode(url, raw, now, now).roadFlow(now).isEmpty())
    }

    @Test fun frenchFeedsUseLocalLegendsAndObservationDatesRatherThanResponseDate() {
        fun feed(x: Double, y: Double, key: String, date: String, states: List<String>) {
            val url = TrafficFlow.request(y, x, 12.0)!!
            assertEquals(url, TrafficFlow.request(y + 0.01, x + 0.01, 17.0))
            val rows = states.mapIndexed { i, state ->
                val stamp = if (i == states.lastIndex) "2026-12-23T05:33:00+00:00" else "2026-12-23T05:49:00+00:00"
                """{"geometry":{"type":"LineString","coordinates":[[$x,$y],[${x + 0.0001},$y]]},
                    "properties":{"$key":"$state","$date":"$stamp"}}"""
            }
            val raw = """{"type":"FeatureCollection","features":[${rows.joinToString(",")}]}"""
            val result = TrafficFlow.decode(url, raw, now, now)
            assertEquals(listOf(1, 2, 3, 4), codes(result))
            val name = if (key == "etat") "Bordeaux" else "Nantes"
            assertTrue(result.roadFlow(now).all { it["source"] == name })
            assertEquals(now + 480_000, result.expires)
        }
        feed(-0.60, 44.82, "etat", "mdate",
            listOf("FLUIDE", "DENSE", "EMBOUTEILLE", "PARALYSE", "INCONNU", "FLUIDE"))
        feed(-1.58, 47.23, "couleur_tp", "mf1_hd", listOf("3", "4", "5", "6", "2", "3"))
    }

    @Test fun barcelonaJoinsCurrentNotPredictedConditionsAndConvertsMadridCivilTime() {
        val url = TrafficFlow.request(41.38, 2.11, 13.0)!!
        val roads = (1..9).joinToString("\r\n") { id ->
            "$id,\"Diagonal, tram $id\",\"2.11203,41.38419,2.10150,41.38163\""
        }
        val raw = (0..6).joinToString("\r\n") { code ->
            "${code + 1}#20261223065000#$code#5"
        } + "\r\n8#20261223063000#4#1\r\n9#20261223075000#1#5\r\n10#20261223065000#2#2"
        val result = TrafficFlow.decode(url, raw, now, now, roads)
        assertEquals(listOf(1, 1, 2, 3, 4), codes(result))
        assertEquals("Barcelona", result.roadFlow(now).first()["source"])
        assertEquals(now + 540_000, result.expires)
    }
}
