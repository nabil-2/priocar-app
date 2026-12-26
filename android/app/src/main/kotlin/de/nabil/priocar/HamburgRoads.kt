package de.nabil.priocar

import com.google.gson.Gson
import java.io.File
import java.io.InputStreamReader
import java.io.StringReader
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.format.ResolverStyle
import java.time.temporal.ChronoUnit
import java.util.concurrent.CancellationException
import javax.xml.parsers.SAXParserFactory
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import org.xml.sax.helpers.DefaultHandler

/** Small citywide planning catalogues. The caller downloads fixed URLs,
 * enforces the network policy and owns activation of the staged output. */
internal object HamburgRoads {
    private const val WFS = "http://www.opengis.net/wfs/2.0"
    private const val GML = "http://www.opengis.net/gml/3.2"
    private const val HH = "https://registry.gdi-de.org/id/de.hh.up"
    private const val MIB = 1024L * 1024
    private const val BUS = "busfahrstreifen"
    private const val WORK = "baustelle"
    private val booleans = setOf("", "Ja", "Nein")
    private val spaces = Regex("\\s+")
    private val day = DateTimeFormatter.ofPattern("dd.MM.uuuu").withResolverStyle(ResolverStyle.STRICT)
    private val fields = setOf(
        "wnr_strassenname", "taxi", "radfahrer", "kommunaltrasse", "lage",
        "titel", "umfang", "organisation", "baubeginn", "bauende",
        "letzteaktualisierung", "istfreigegeben", "iststoerung"
    )
    private class Layer(val service: String, val name: String, val count: IntRange) {
        val url = "https://geodienste.hamburg.de/$service?service=WFS&version=2.0.0&" +
            "request=GetFeature&typeNames=de.hh.up:$name&srsName=EPSG:4326"
    }
    private val layers = listOf(
        Layer("wfs_hh_busfahrstreifen", BUS, 350..1000),
        Layer("wfs_verkehrskameras", "verkehrskameras", 12..300),
        Layer("wfs_verkehrskameras", "verkehr_kameras_internet", 10..300),
        Layer("hh_wfs_baustellen", WORK, 35..2000)
    )

    private fun poll(cancelled: () -> Boolean) {
        if (cancelled() || Thread.currentThread().isInterrupted) {
            throw CancellationException("Hamburg roads cancelled")
        }
    }

    private class Collection(
        val layer: Layer,
        val hits: Boolean,
        val cancelled: () -> Boolean
    ) : DefaultHandler() {
        private var depth = 0
        private var feature = false
        private var geometry = false
        private var field: String? = null
        private val buffer = StringBuilder()
        private val values = mutableMapOf<String, String>()
        private val ids = HashSet<String>()
        val rows = ArrayList<List<Any>>()
        lateinit var stamp: Instant
        var matched: Int? = null
        private var returned = -1

        override fun resolveEntity(publicId: String?, systemId: String?): InputSource =
            throw SAXException("External entity")
        override fun error(e: SAXParseException) = throw e
        override fun fatalError(e: SAXParseException) = throw e

        override fun startElement(uri: String, local: String, qName: String, a: Attributes) {
            require(++depth <= 12 && field == null)
            when (depth) {
                1 -> {
                    require(uri == WFS && local == "FeatureCollection" && a.getValue("", "next") == null)
                    stamp = OffsetDateTime.parse(a.getValue("", "timeStamp")).toInstant()
                    val total = requireNotNull(a.getValue("", "numberMatched"))
                    matched = if (total == "unknown") null else total.toInt()
                    returned = requireNotNull(a.getValue("", "numberReturned")).toInt()
                }
                2 -> {
                    poll(cancelled)
                    require(!hits && uri == WFS && local == "member" && ids.size < layer.count.last)
                    values.clear()
                    feature = false
                }
                3 -> {
                    require(!feature && uri == HH && local == layer.name)
                    val id = requireNotNull(a.getValue(GML, "id"))
                    require(id.isNotBlank() && id.length <= 180 && ids.add(id))
                    feature = true
                }
                4 -> {
                    require(uri == HH)
                    geometry = local == if (layer.name == WORK) "tns_koordinate_value" else "geom"
                    if (local in fields) field = local
                }
                5 -> if (geometry) {
                    require(uri == GML && local == (if (layer.name == BUS) "LineString" else "Point"))
                    require(a.getValue("", "srsName") == "EPSG:4326")
                }
                6 -> if (geometry) {
                    require(uri == GML && local == (if (layer.name == BUS) "posList" else "pos"))
                    require((a.getValue("", "srsDimension") ?: "2") == "2")
                    field = "xy"
                }
            }
        }

        override fun characters(ch: CharArray, start: Int, length: Int) {
            if (field == null) return
            require(buffer.length + length <= if (field == "xy") 65536 else 8192)
            buffer.append(ch, start, length)
        }

        override fun endElement(uri: String, local: String, qName: String) {
            field?.let {
                require(values.put(it, buffer.toString().trim()) == null)
                buffer.setLength(0)
                field = null
            }
            if (depth == 4) geometry = false
            if (depth == 2) {
                require(feature)
                record()?.let(rows::add)
            }
            depth--
        }

        private fun required(key: String, limit: Int) = values.getValue(key).also {
            require(it.length in 1..limit)
        }

        private fun flag(key: String): Boolean {
            val value = values[key].orEmpty()
            require(value in booleans)
            return value == "Ja"
        }

        private fun record(): List<Any>? {
            if (layer.name == WORK) {
                val published = values["istfreigegeben"]
                val disrupted = values["iststoerung"]
                if (published == "false" || disrupted == "false") return null
                require(published == "true" && disrupted == "true")
            }
            val xy = required("xy", 65536).split(spaces)
            require(if (layer.name == BUS) xy.size in 4..4000 && xy.size % 2 == 0 else xy.size == 2)
            val points = xy.mapIndexed { i, token ->
                val x = token.toDouble()
                if (i % 2 == 0) require(x > 9.6 && x < 10.4)
                else require(x > 53.3 && x < 53.8)
                x
            }
            return when (layer.name) {
                BUS -> listOf(
                    required("wnr_strassenname", 256), flag("radfahrer"), flag("taxi"),
                    flag("kommunaltrasse"), points
                )
                WORK -> {
                    val begin = required("baubeginn", 10)
                    val end = required("bauende", 10)
                    require(LocalDate.parse(begin, day) <= LocalDate.parse(end, day))
                    require(points[1] >= 53.35)
                    val organization = values["organisation"].orEmpty()
                    val changed = values["letzteaktualisierung"].orEmpty()
                    require(organization.length <= 256 && changed.length <= 40)
                    listOf(
                        required("titel", 256), required("umfang", 4096), organization,
                        begin, end, changed, points[0], points[1]
                    )
                }
                else -> listOf(required("lage", 160), points[0], points[1])
            }
        }

        fun parse(file: File) {
            val xml = InputStreamReader(file.inputStream().buffered(), Charsets.UTF_8.newDecoder())
                .use { it.readText() }.removePrefix("\uFEFF")
            require("<!DOCTYPE" !in xml && "<!ENTITY" !in xml)
            val parser = SAXParserFactory.newInstance().apply { isNamespaceAware = true }.newSAXParser()
            parser.parse(InputSource(StringReader(xml)), this)
            require(depth == 0)
            if (hits) {
                require(returned == 0 && requireNotNull(matched) in layer.count)
            } else {
                // A streamed deegree response uses unknown/0 even when it
                // contains hundreds of entries. Compare to the hits request.
                require(ids.size in layer.count && (matched == null || matched == ids.size))
                require(returned == ids.size || (matched == null && returned == 0))
                require(rows.size in layer.count)
            }
        }

        fun checkCount(total: Int) {
            require(ids.size == total) { "Partial Hamburg catalogue" }
        }

        fun checkTime(now: Instant) {
            require(stamp in now.minus(24, ChronoUnit.HOURS)..now.plusSeconds(120)) {
                "Stale Hamburg catalogue"
            }
        }
    }

    fun build(output: File, nowMs: Long, fetch: (String) -> File, cancelled: () -> Boolean): Int {
        val started = System.nanoTime()
        var bytes = 0L
        fun download(layer: Layer, hits: Boolean): Collection {
            poll(cancelled)
            val file = fetch(layer.url + if (hits) "&resultType=hits" else "")
            poll(cancelled)
            val limit = if (hits) 65536L else 2 * MIB
            require(file.isFile && file.length() in 1..limit)
            bytes += file.length()
            require(bytes <= 15 * MIB)
            return Collection(layer, hits, cancelled).apply {
                parse(file)
                checkTime(Instant.ofEpochMilli(nowMs).plusNanos(System.nanoTime() - started))
            }
        }

        val data = linkedMapOf<String, Any>()
        var count = 0
        for (layer in layers) {
            val total = requireNotNull(download(layer, true).matched)
            val response = download(layer, false)
            response.checkCount(total)
            data[layer.name] = listOf(response.stamp.toString(), response.rows)
            count += response.rows.size
        }
        val now = Instant.ofEpochMilli(nowMs).plusNanos(System.nanoTime() - started)
        val catalog = linkedMapOf(
            "version" to 1,
            "asOf" to now.truncatedTo(ChronoUnit.SECONDS).toString(),
            "attribution" to "Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende",
            "license" to "Datenlizenz Deutschland – Namensnennung – Version 2.0",
            "licenseUrl" to "https://www.govdata.de/dl-de/by-2-0",
            "changes" to "Felder ausgewählt und für die örtliche Routenplanung zusammengefasst.",
            "sources" to layers.associate { it.name to it.url },
            "layers" to data
        )
        poll(cancelled)
        val tmp = File.createTempFile(".roads-", ".tmp", output.absoluteFile.parentFile)
        try {
            tmp.bufferedWriter().use { Gson().toJson(catalog, it) }
            require(tmp.length() in 1..8 * MIB)
            poll(cancelled)
            check(tmp.renameTo(output)) { "Cannot stage Hamburg roads" }
            return count
        } finally {
            tmp.delete()
        }
    }
}
