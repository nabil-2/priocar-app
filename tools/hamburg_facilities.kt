package de.nabil.priocar

import java.io.File
import java.net.HttpURLConnection
import java.net.URI
import java.nio.file.Files

/** JVM-only regeneration of the bundled PCF1. No app networking or location. */
fun main(args: Array<String>) {
    val target = File(args.single())
    require(!target.exists()) { "Neuen Ausgabepfad verwenden." }
    val scratch = Files.createTempFile("hamburg-", ".xml").toFile()
    try {
        val count = HamburgFacilities.build(target, System.currentTimeMillis(), { url ->
            val uri = URI(url)
            require(uri.scheme == "https" && uri.authority == "geodienste.hamburg.de")
            val limit = when {
                url.endsWith("&resultType=hits") -> 16384
                uri.path == "/HH_WFS_Parkscheinautomaten" -> 8 shl 20
                else -> 1 shl 20
            }
            val connection = uri.toURL().openConnection() as HttpURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 15000
                connection.readTimeout = 45000
                connection.setRequestProperty("Accept-Encoding", "identity")
                connection.setRequestProperty("User-Agent", "PrioCar/1 (https://github.com/nabil-2/priocar-app)")
                require(connection.responseCode == 200 && connection.contentLengthLong <= limit)
                val bytes = connection.inputStream.use { it.readNBytes(limit + 1) }
                require(bytes.size in 1..limit)
                require(connection.contentLengthLong < 0 || bytes.size.toLong() == connection.contentLengthLong)
                scratch.writeBytes(bytes)
                scratch
            } finally {
                connection.disconnect()
            }
        }, { false })
        println("$count Orte, ${target.length()} Byte")
    } finally {
        scratch.delete()
    }
}
