package de.nabil.priocar

import java.io.DataOutputStream
import java.io.File
import java.io.FilterReader
import java.io.InputStreamReader
import java.time.Instant
import java.util.concurrent.CancellationException
import java.util.zip.CRC32
import java.util.zip.CheckedOutputStream
import javax.xml.parsers.SAXParserFactory
import kotlin.math.roundToInt
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.helpers.DefaultHandler

/** WFS 2.0, Freie und Hansestadt Hamburg (BVM/LBV), dl-de/by-2-0.
 * Only static hints enter PCF1. Downloads and promotion belong to the caller.
 */
internal object HamburgFacilities {
    private const val WFS = "http://www.opengis.net/wfs/2.0"
    private const val GML = "http://www.opengis.net/gml/3.2"
    private const val HH = "https://registry.gdi-de.org/id/de.hh.up"
    private const val CRS = "urn:ogc:def:crs:EPSG::4326"
    private const val MIB = 1024L * 1024

    // Order and lower bounds after filtering are also part of the Dart reader.
    private enum class Layer(
        path: String, val type: String, val range: IntRange, val limit: Long = MIB,
    ) {
        GARAGE("wfs_parkhaeuser", "parkhaeuser", 100..300),
        RAIL("HH_WFS_P_und_R", "p_und_r", 30..150),
        METER("HH_WFS_Parkscheinautomaten", "parkscheinautomaten", 1700..4000, 8 * MIB),
        BIKE("HH_WFS_Stadtrad", "stadtrad_stationen", 300..600);

        val url = "https://geodienste.hamburg.de/$path?service=WFS&request=GetFeature" +
            "&version=2.0.0&typeNames=de.hh.up%3A$type&srsName=urn%3Aogc%3Adef%3Acrs%3AEPSG%3A%3A4326"
        val geometry = if (type == "parkhaeuser") "position" else "geom"
    }

    private fun active(cancelled: () -> Boolean) {
        if (cancelled() || Thread.currentThread().isInterrupted) throw CancellationException()
    }

    fun build(output: File, nowMs: Long, fetch: (String) -> File, cancelled: () -> Boolean): Int {
        val layers = Layer.entries.map { layer ->
            fun read(count: Int?): CollectionHandler {
                active(cancelled)
                val file = fetch(layer.url + if (count == null) "&resultType=hits" else "")
                active(cancelled)
                require(file.length() in 1..(if (count == null) 16384L else layer.limit))
                val handler = CollectionHandler(layer, nowMs, count, cancelled)
                val parser = SAXParserFactory.newInstance().apply { isNamespaceAware = true }.newSAXParser()
                file.inputStream().buffered().use { stream ->
                    // Feed strictly decoded characters, including on Android's Expat.
                    // Neither a DTD nor a custom entity can reach the XML parser.
                    val reader = object : FilterReader(InputStreamReader(stream, Charsets.UTF_8.newDecoder())) {
                        var afterOpen = false
                        var declaration = false
                        override fun read(buffer: CharArray, off: Int, len: Int): Int {
                            active(cancelled)
                            val size = super.read(buffer, off, len)
                            for (i in off until off + size) {
                                require(!declaration || buffer[i] == '-') // WFS comments
                                declaration = afterOpen && buffer[i] == '!'
                                afterOpen = buffer[i] == '<'
                            }
                            return size
                        }
                        override fun read(): Int {
                            val one = CharArray(1)
                            return if (read(one, 0, 1) < 0) -1 else one[0].code
                        }
                    }
                    parser.parse(InputSource(reader), handler)
                }
                handler.verify()
                return handler
            }
            // Hamburg currently reports "unknown"/0 for populated collections.
            // A separate hits query gives the count to check before filtering.
            val hits = read(null)
            read(hits.matched)
        }

        active(cancelled)
        require(output.createNewFile() || (output.isFile && output.length() == 0L))
        try {
            val crc = CRC32()
            DataOutputStream(CheckedOutputStream(output.outputStream().buffered(), crc)).use { out ->
                out.writeBytes("PCF1")
                out.writeLong(layers.minOf { it.stamp })
                for (layer in layers) {
                    out.writeInt(layer.rows.size)
                    for (row in layer.rows) {
                        active(cancelled)
                        out.writeInt(row.lat)
                        out.writeInt(row.lon)
                        for (label in listOf(row.name, row.address, row.notes, row.tariff)) {
                            val bytes = label.toByteArray()
                            require(bytes.size <= 2048)
                            out.writeShort(bytes.size)
                            out.write(bytes)
                        }
                        require(out.size() <= 4 * MIB - 4)
                    }
                }
                out.writeInt(crc.value.toInt())
            }
            active(cancelled)
            return layers.sumOf { it.rows.size }
        } catch (e: Throwable) {
            output.delete()
            throw e
        }
    }

    private val spaces = Regex("""\s+""")
    private val unsafe = Regex("""[\p{Cc}\p{Cf}<>]|https?://""", RegexOption.IGNORE_CASE)
    private val weekdays = listOf("Mo", "Di", "Mi", "Do", "Fr", "Sa", "So")
    private val clock = Regex("""(?:[01]\d|2[0-3]):[0-5]\d|24:00""")
    private val number = Regex("""\d{1,3}(?:[.,]\d{1,3})?""")
    private data class Row(
        val lat: Int, val lon: Int, val name: String, val address: String = "",
        val notes: String = "", val tariff: String = "",
    )

    private class CollectionHandler(
        private val layer: Layer, private val now: Long, private val expected: Int?,
        private val cancelled: () -> Boolean,
    ) : DefaultHandler() {
        var stamp = 0L
        var matched = 0
        val rows = mutableListOf<Row>()
        private val ids = mutableSetOf<String>()
        private val sites = mutableSetOf<Triple<Int, Int, String>>()
        private val fields = mutableMapOf<String, String>()
        private val value = StringBuilder()
        private var depth = 0
        private var geometry = false
        private var point: Pair<Int, Int>? = null

        override fun resolveEntity(publicId: String?, systemId: String?): InputSource =
            error("Externe XML-Quelle.")

        override fun startElement(uri: String, local: String, q: String, a: Attributes) {
            require(a.length <= 32)
            when (++depth) {
                1 -> {
                    require(uri == WFS && local == "FeatureCollection" && a.getValue("next") == null)
                    stamp = Instant.parse(a.getValue("timeStamp")).toEpochMilli()
                    require(stamp in (now - 86_400_000)..(now + 300_000))
                    val raw = a.getValue("numberMatched")
                    val returned = a.getValue("numberReturned").toInt()
                    if (expected == null) {
                        matched = raw.toInt()
                        require(matched in layer.range && returned == 0)
                    } else {
                        require(raw == "unknown" || raw == expected.toString())
                        require(returned == 0 || returned == expected)
                    }
                }
                2 -> {
                    active(cancelled)
                    require(uri == WFS && local == "member" && expected != null && ids.size < expected)
                    fields.clear()
                    point = null
                }
                3 -> {
                    require(uri == HH && local == layer.type && fields.isEmpty())
                    val id = a.getValue(GML, "id")
                    require(!id.isNullOrBlank() && id.length <= 128 && ids.add(id))
                }
                4 -> {
                    require(uri == HH && fields.size < 100 && local.length <= 100 && local !in fields)
                    geometry = local == layer.geometry
                    value.setLength(0)
                }
                5 -> require(geometry && uri == GML && local == "Point" && a.getValue("srsName") == CRS)
                6 -> require(uri == GML && local == "pos" && point == null)
                else -> error("Unbekannte GML-Struktur.")
            }
        }

        override fun characters(ch: CharArray, start: Int, length: Int) {
            if (depth == 4 || depth == 6) {
                require(value.length + length <= 2048)
                value.append(ch, start, length)
            } else {
                for (i in start until start + length) require(ch[i].isWhitespace())
            }
        }

        override fun endElement(uri: String, local: String, q: String) {
            when (depth--) {
                6 -> {
                    val pair = value.trim().split(spaces)
                    require(pair.size == 2)
                    val lat = pair[0].toDouble()
                    val lon = pair[1].toDouble()
                    require((lat == 0.0 && lon == 0.0) ||
                        (lat in 53.35..53.80 && lon in 9.65..10.35))
                    point = (lat * 1e6).roundToInt() to (lon * 1e6).roundToInt()
                }
                4 -> {
                    val text = value.toString().trim().replace(spaces, " ")
                    fields[local] = if (unsafe.containsMatchIn(text)) "" else text
                }
                2 -> {
                    require(fields.isNotEmpty())
                    // The city lists a meter without geometry and a bicycle hub at (0,0).
                    val (lat, lon) = point ?: return
                    if (lat == 0 && lon == 0) return
                    val row = entry(lat, lon) ?: return
                    require(row.name.isNotBlank() && sites.add(Triple(lat, lon, row.name)))
                    rows.add(row)
                }
            }
        }

        fun verify() {
            require(stamp > 0 && depth == 0)
            if (expected == null) return
            require(ids.size == expected && rows.size in layer.range && rows.size * 100 >= expected * 98)
            // Reject e.g. a provider defaulting a whole layer to one map pin.
            require(rows.map { it.lat to it.lon }.toSet().size * 100 >= rows.size * 98)
            if (layer != Layer.BIKE) {
                require(rows.count { it.address.isNotBlank() } * 10 >= rows.size * 9)
            }
            if (layer == Layer.METER || layer == Layer.GARAGE) {
                require(rows.count { it.tariff.isNotBlank() } * 10 >= rows.size * 8)
            }
        }

        private fun label(key: String) = fields[key].orEmpty()
        private fun hint(key: String, prefix: String) =
            label(key).takeIf { it.isNotBlank() }?.let { "$prefix $it" }
        private fun quantity(key: String, low: Double, high: Double): String? {
            val s = label(key)
            if (!number.matches(s) || s.replace(',', '.').toDouble() !in low..high) return null
            return s.replace('.', ',')
        }

        private fun entry(lat: Int, lon: Int): Row? {
            val name = label("name")
            val height = quantity("einfahrtshoehe_in_meter", 1.0, 10.0)?.let { "Einfahrtshöhe $it m" }
            return when (layer) {
                Layer.BIKE -> Row(lat, lon, name)
                Layer.GARAGE -> Row(lat, lon, name,
                    if (label("strasse").isEmpty()) "" else "${label("strasse")} ${label("hausnr")}".trim(),
                    listOfNotNull(height, hint("einfahrt", "Zufahrt"), hint("oeffnungszeit", "Öffnungszeiten"))
                        .joinToString(" · "), label("preise"))
                Layer.RAIL -> Row(lat, lon, name, label("adresse"),
                    listOfNotNull(height, hint("linie", "Linie"), "HVV-Fahrt und Parkbedingungen prüfen")
                        .joinToString(" · "),
                    quantity("ticket_1_tag", 0.01, 100.0)?.let { "Tageskarte $it €" }.orEmpty())
                Layer.METER -> {
                    if (!label("status").equals("aktiv", true)) return null
                    val street = label("strasse")
                    val id = label("standort_nummer")
                    require(street.isNotEmpty() && id.isNotEmpty())
                    val notes = listOfNotNull(
                        hint("bewohnerparkzone", "Bewohnerparkzone"),
                        hint("zahlungsart", "Zahlungsart"),
                        quantity("hoechstparkdauer_std", 0.01, 168.0)?.let { "Höchstdauer $it Std." },
                    ).joinToString(" · ")
                    val price = quantity("gebuehr_eur_std", 0.01, 100.0)
                    val tariff = if (price == null) "" else listOfNotNull(
                        hint("tarifzone", "Zone"), "$price €/Std.",
                        quantity("minimalgebuehr_eur", 0.01, 100.0)?.let { "mind. $it €" },
                        times(),
                    ).joinToString(" · ")
                    Row(lat, lon, "$street · Nr. $id",
                        "${label("postleitzahl")} Hamburg ${label("stadtteil")}".trim(), notes, tariff)
                }
            }
        }

        private fun times(): String? {
            val groups = linkedMapOf<String, MutableList<String>>()
            for (day in weekdays) {
                val start = label(day.lowercase() + "von")
                val end = label(day.lowercase() + "bis")
                if (clock.matches(start) && start != "24:00" && clock.matches(end) && start != end) {
                    groups.getOrPut("$start–$end") { mutableListOf() }.add(day)
                }
            }
            return groups.entries.joinToString(" · ") { (period, days) ->
                days.joinToString("/") + " " + period
            }.ifEmpty { null }
        }
    }
}
