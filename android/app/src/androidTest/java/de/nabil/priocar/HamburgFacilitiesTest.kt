package de.nabil.priocar

import java.io.DataInputStream
import java.io.File
import java.time.Instant
import java.util.concurrent.CancellationException
import java.util.zip.CRC32
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class HamburgFacilitiesTest {
    @get:Rule val folder = TemporaryFolder()
    private val now = Instant.parse("2026-12-26T10:00:00Z").toEpochMilli()
    private val layers = linkedMapOf(
        "parkhaeuser" to 100, "p_und_r" to 30,
        "parkscheinautomaten" to 1701, "stadtrad_stationen" to 301,
    )
    private val output get() = File(folder.root, "result.pcf")
    private val calls = mutableListOf<String>()

    private fun source(url: String): String {
        calls.add(url)
        val type = url.substringAfter("typeNames=de.hh.up%3A").substringBefore('&')
        val count = layers.getValue(type)
        val hits = url.endsWith("&resultType=hits")
        val tag = if (type == "parkhaeuser") "position" else "geom"
        return buildString {
            append("""<w:FeatureCollection xmlns:w="http://www.opengis.net/wfs/2.0"
                xmlns:g="http://www.opengis.net/gml/3.2" xmlns:h="https://registry.gdi-de.org/id/de.hh.up"
                timeStamp="2026-12-26T09:59:00Z" numberMatched="${if (hits) count else "unknown"}" numberReturned="0">""")
            if (!hits) repeat(count) { i ->
                append("""<w:member><h:$type g:id="id-$i"><h:name>Testort $i</h:name>""")
                append("<h:status>aktiv</h:status><h:stellplaetze_frei>GEHEIM</h:stellplaetze_frei>")
                append("<h:strasse>Straße $i</h:strasse><h:adresse>Weg $i</h:adresse>")
                append("<h:preise>1 € je Stunde</h:preise><h:ticket_1_tag>0</h:ticket_1_tag>")
                append("<h:gebuehr_eur_std>2.5</h:gebuehr_eur_std><h:standort_nummer>$i</h:standort_nummer>")
                append("<h:stadtteil>Viertel</h:stadtteil><h:einfahrtshoehe_in_meter>2.1</h:einfahrtshoehe_in_meter>")
                append("<h:movon>09:00</h:movon><h:mobis>18:00</h:mobis>")
                if (type != "parkscheinautomaten" || i != 0) {
                    val point = if (type == "stadtrad_stationen" && i == 0) "0 0" else "53.${550000+i} 9.99"
                    append("""<h:$tag><g:Point srsName="urn:ogc:def:crs:EPSG::4326"><g:pos>$point</g:pos></g:Point></h:$tag>""")
                }
                append("</h:$type></w:member><!-- WFS -->")
            }
            append("</w:FeatureCollection>")
        }
    }

    private fun build(
        cancelled: () -> Boolean = { false },
        change: (String) -> String = { it },
    ): Int = HamburgFacilities.build(output, now, { url ->
        File(folder.root, "download").apply { writeText(change(source(url))) }
    }, cancelled)

    @Test fun canonicalSequentialReadsStaticFieldsOnly() {
        assertTrue(output.createNewFile())
        assertEquals(2130, build())
        assertEquals(8, calls.distinct().size)
        for ((i, paths) in listOf("wfs_parkhaeuser", "HH_WFS_P_und_R",
            "HH_WFS_Parkscheinautomaten", "HH_WFS_Stadtrad").withIndex()) {
            val url = "https://geodienste.hamburg.de/$paths?service=WFS&request=GetFeature" +
                "&version=2.0.0&typeNames=de.hh.up%3A${layers.keys.elementAt(i)}" +
                "&srsName=urn%3Aogc%3Adef%3Acrs%3AEPSG%3A%3A4326"
            assertEquals(listOf("$url&resultType=hits", url), calls.subList(2 * i, 2 * i + 2))
        }
        val bytes = output.readBytes()
        assertFalse(String(bytes).contains("GEHEIM"))
        val input = DataInputStream(bytes.inputStream())
        fun text() = String(ByteArray(input.readUnsignedShort()).apply { input.readFully(this) })
        assertEquals(0x50434631, input.readInt())
        assertEquals(now - 60000, input.readLong())
        for ((i, count) in listOf(100, 30, 1700, 300).withIndex()) {
            assertEquals(count, input.readInt())
            repeat(count) {
                assertEquals(53550000 + it + (if (i >= 2) 1 else 0), input.readInt())
                assertEquals(9990000, input.readInt())
                assertTrue(text().isNotBlank())
                text()
                val notes = text()
                val tariff = text()
                when (i) {
                    0 -> assertTrue(notes.contains("2,1 m") && tariff.contains("1 €"))
                    1 -> assertEquals("", tariff)
                    2 -> assertTrue(tariff.contains("2,5 €/Std.") && tariff.contains("Mo 09:00–18:00"))
                    3 -> assertEquals("", notes + tariff)
                }
            }
        }
        assertEquals(CRC32().apply { update(bytes, 0, bytes.size - 4) }.value.toInt(), input.readInt())
        assertEquals(-1, input.read())
    }

    @Test fun rejectPartialOrUntrustedCollections() {
        val changes = listOf<(String) -> String>(
            { it.dropLast(10) },
            { it.replace("2026-12-26", "2026-12-24") },
            { it.replace("09:59", "10:59") },
            { it.replace("Matched=\"100\"", "Matched=\"101\"") },
            { it.replace("numberReturned", "next=\"more\" numberReturned") },
            { it.replace("id-1\"", "id-0\"") },
            { it.replace("parkhaeuser", "falsch") },
            { it.replace("EPSG::4326", "EPSG::25832") },
            { it.replace("53.550000 9.99", "9.99 53.55") },
            { it.replace(Regex("""53[.]55[0-9]{4}"""), "53.55") },
            { it.replace("h:preise", "h:unknown") },
            { "<!DOCTYPE a [<!ENTITY x SYSTEM 'file:///example'>]>$it" },
        )
        for ((i, change) in changes.withIndex()) {
            assertTrue("case $i", runCatching { build(change = change) }.isFailure)
            assertFalse(output.exists())
        }
    }

    @Test fun interruptedDownloadAndCancellationLeaveNoCandidate() {
        val failure = runCatching {
            HamburgFacilities.build(output, now, { error("offline") }, { false })
        }.exceptionOrNull()
        assertTrue(failure is IllegalStateException)
        assertFalse(output.exists())
        assertTrue(runCatching { build(cancelled = { output.exists() }) }.exceptionOrNull() is CancellationException)
        assertFalse(output.exists())
        calls.clear()
        assertTrue(runCatching { build(cancelled = { calls.size == 2 }) }.exceptionOrNull() is CancellationException)
        assertEquals(2, calls.size)
        assertFalse(output.exists())
    }
}
