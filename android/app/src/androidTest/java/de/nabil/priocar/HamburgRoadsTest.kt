package de.nabil.priocar

import com.google.gson.JsonParser
import java.io.File
import java.time.Instant
import java.util.concurrent.CancellationException
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class HamburgRoadsTest {
    @get:Rule val folder = TemporaryFolder()
    private val now = Instant.parse("2026-12-26T10:00:00Z").toEpochMilli()
    private val sizes = mapOf(
        "busfahrstreifen" to 350, "verkehrskameras" to 12,
        "verkehr_kameras_internet" to 10, "baustelle" to 36
    )
    private val seen = mutableListOf<String>()
    private val output get() = File(folder.root, "roads.json")

    private fun payload(name: String, hits: Boolean): String = buildString {
        val count = sizes.getValue(name)
        val total = if (hits) count.toString() else "unknown"
        append("""<w:FeatureCollection xmlns:w="http://www.opengis.net/wfs/2.0"
             xmlns:g="http://www.opengis.net/gml/3.2" xmlns:h="https://registry.gdi-de.org/id/de.hh.up"
             timeStamp="2026-12-26T10:00:00Z" numberMatched="$total" numberReturned="0">""")
        if (!hits) repeat(count) { i ->
            append("""<w:member><h:$name g:id="item-$i">""")
            val geometry = if (name == "baustelle") "tns_koordinate_value" else "geom"
            when (name) {
                "baustelle" -> append("""
                    <h:titel>Musterstraße</h:titel><h:umfang>täglich 22 bis 6 Uhr</h:umfang>
                    <h:baubeginn>25.12.2026</h:baubeginn><h:bauende>27.12.2026</h:bauende>
                    <h:istfreigegeben>${i != 0}</h:istfreigegeben><h:iststoerung>true</h:iststoerung>""")
                "busfahrstreifen" -> append("""
                    <h:wnr_strassenname>Musterstraße</h:wnr_strassenname>
                    <h:taxi>Ja</h:taxi><h:kommunaltrasse>Nein</h:kommunaltrasse>""")
                else -> append("""
                    <h:lage>Kamera $i</h:lage>
                    <h:anbieter_url>https://example.invalid/bild</h:anbieter_url>""")
            }
            append("<h:$geometry>")
            if (name == "busfahrstreifen") {
                append("""<g:LineString srsName="EPSG:4326"><g:posList>10 53.55 10 53.56</g:posList></g:LineString>""")
            } else {
                append("""<g:Point srsName="EPSG:4326"><g:pos>10 53.55</g:pos></g:Point>""")
            }
            append("</h:$geometry></h:$name></w:member>")
        }
        append("</w:FeatureCollection>")
    }

    private fun build(
        cancelled: () -> Boolean = { false },
        change: (String, String) -> String = { _, xml -> xml }
    ): Int = HamburgRoads.build(output, now, { url ->
        seen.add(url)
        val layer = url.substringAfter("typeNames=de.hh.up:").substringBefore('&')
        val hits = url.endsWith("&resultType=hits")
        File(folder.root, "$layer-$hits.xml").apply { writeText(change(url, payload(layer, hits))) }
    }, cancelled)

    @Test fun fixedDownloadsCompactPublicFieldsAndCountPublishedDisruptions() {
        assertEquals(407, build())
        assertEquals(8, seen.distinct().size)
        assertTrue(seen.all {
            it.startsWith("https://geodienste.hamburg.de/") && !it.contains("bbox", true)
        })
        val raw = output.readText()
        assertFalse(raw.contains("example.invalid"))
        assertFalse(raw.contains("item-"))
        val json = JsonParser.parseString(raw).asJsonObject
        assertEquals(1, json.get("version").asInt)
        assertEquals(4, json.getAsJsonObject("sources").size())
        val layers = json.getAsJsonObject("layers")
        val works = layers.getAsJsonArray("baustelle")[1].asJsonArray
        assertEquals(35, works.size())
        assertEquals("täglich 22 bis 6 Uhr", works[0].asJsonArray[1].asString)
        val first = layers.getAsJsonArray("busfahrstreifen")[1].asJsonArray[0].asJsonArray
        assertTrue(first[2].asBoolean)
        assertFalse(first[1].asBoolean)
        assertEquals(4, first[4].asJsonArray.size())
    }

    private fun reject(change: (String, String) -> String) {
        output.writeText("previous")
        val error = runCatching { build(change = change) }.exceptionOrNull()
        assertTrue(error is Exception)
        assertEquals("previous", output.readText())
        assertFalse(folder.root.listFiles()!!.any { it.name.endsWith(".tmp") })
    }

    @Test fun rejectPartialChangedMismatchedOrDuplicateSources() {
        reject { _, xml -> xml.replace("Matched=\"350\"", "Matched=\"351\"") }
        reject { _, xml -> xml.replace("Matched=\"350\"", "Matched=\"unknown\"") }
        reject { _, xml -> xml.replace("item-1\"", "item-0\"") }
        reject { _, xml -> xml.replace("Returned=\"0\"", "Returned=\"2\"") }
        reject { _, xml -> xml.replace("unknown", "349") }
        reject { _, xml -> xml.replace("timeStamp=", "next=\"more\" timeStamp=") }
        reject { _, xml -> xml.replace("h:busfahrstreifen", "h:ferry") }
        reject { _, xml -> xml.dropLast(5) }
        reject { _, _ -> " ".repeat(65537) }
        reject { url, xml -> if (url.endsWith("hits")) xml else " ".repeat(2097153) }
    }

    @Test fun rejectUnsafeOrImplausibleData() {
        reject { _, xml -> "<!DOCTYPE a [<!ENTITY x 'test'>]>$xml" }
        reject { _, xml -> xml.replace("10 53.55", "53.55 10") }
        reject { _, xml -> xml.replace("EPSG:4326", "EPSG:25832") }
        reject { _, xml -> xml.replace("10 53.55", "NaN 53.55") }
        reject { _, xml -> xml.replace(">Ja<", ">Unbekannt<") }
        reject { url, xml -> if (url.endsWith("hits")) xml else xml.replace("2026-12-26T10", "2026-12-25T09") }
        reject { _, xml -> xml.replace("2026-12-26T10", "2026-12-26T11") }
        reject { _, xml -> xml.replace("25.12.2026", "29.12.2026") }
        reject { _, xml -> xml.replace("25.12.2026", "31.11.2026") }
        reject { _, xml -> xml.replace("iststoerung>true", "iststoerung>false") }
    }

    @Test fun cancelledCommitAndDownloadErrorsPreserveLastVersion() {
        output.writeText("previous")
        val failure = runCatching {
            build(cancelled = {
                seen.size == 8 && folder.root.listFiles()!!.any { it.name.endsWith(".tmp") }
            })
        }.exceptionOrNull()
        assertTrue(failure is CancellationException)
        assertFalse(folder.root.listFiles()!!.any { it.name.endsWith(".tmp") })
        assertEquals("previous", output.readText())
        reject { url, xml -> if ("baustelle" in url) throw java.io.IOException() else xml }
    }

    @Test fun stopBeforeFetchAndDuringParsing() {
        for (limit in listOf(0, 40)) {
            seen.clear()
            var ticks = 0
            val failure = runCatching { build(cancelled = { ++ticks > limit }) }.exceptionOrNull()
            assertTrue(failure is CancellationException)
            assertEquals(if (limit == 0) 0 else 2, seen.size)
            assertFalse(output.exists())
        }
    }
}
