package de.nabil.priocar

import com.google.gson.Gson
import com.google.gson.JsonParser
import java.io.File
import java.time.Instant

/**
 * Reuse the production validation on eight local WFS files. No device,
 * account or network is needed for this step. See docs/offline-roads.md.
 */
fun main(args: Array<String>) {
    require(args.size == 3) { "RoadsSeedKt DIRECTORY ISO_UTC_CAPTURE_TIME DESTINATION" }
    val directory = File(args[0])
    val capture = Instant.parse(args[1])
    val output = File(args[2])
    val snapshot = File.createTempFile("hamburg-roads-", ".json", directory)
    try {
        HamburgRoads.build(snapshot, capture.toEpochMilli(), { url ->
            val name = url.substringAfter("typeNames=de.hh.up:").substringBefore('&')
            File(directory, name + if (url.endsWith("&resultType=hits")) ".hits" else ".xml")
        }, { false })
        val data = snapshot.bufferedReader().use { JsonParser.parseReader(it).asJsonObject }
        val layers = data.getAsJsonObject("layers")
        layers.remove("baustelle")
        data.getAsJsonObject("sources").remove("baustelle")
        val asOf = layers.entrySet().maxOf { Instant.parse(it.value.asJsonArray[0].asString) }
        data.addProperty("asOf", asOf.toString())
        data.addProperty("initial", true)
        data.addProperty("changes", "Auswahl von Busfahrstreifen und Kamerastandorten zur örtlichen Routenplanung.")
        val bytes = (Gson().toJson(data) + "\n").toByteArray()
        require(bytes.size in 1..2 * 1024 * 1024)
        output.writeBytes(bytes)
    } finally {
        snapshot.delete()
    }
}
