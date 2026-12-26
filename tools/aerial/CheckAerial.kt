package de.nabil.priocar

import java.io.File
import kotlin.math.*

/** Run on a JVM with AerialGrid.kt and AerialProvider.kt. No map SDK,
 * credentials, GPS input or network access required. */
fun main(args: Array<String>) {
    val index = AerialGrid(File(args.single()).inputStream())
    fun tile(x: Double, y: Double, z: Int = 17): AerialTile {
        val n = 1 shl z
        return AerialTile(z, floor((x + 180) * n / 360).toInt(),
            floor((1 - asinh(tan(Math.toRadians(y))) / PI) * n / 2).toInt())
    }
    val sites = listOf(
        Triple("SH", 10.137, 54.32), Triple("HH", 9.9937, 53.5504),
        Triple("HB", 8.805, 53.076), Triple("BHV", 8.582, 53.543),
        Triple("NI", 9.7344, 52.3732), Triple("NRW", 6.956, 50.938),
        Triple("HE", 8.678, 50.11), Triple("SL", 6.995, 49.24),
        Triple("RP", 8.273, 49.999), Triple("BW", 9.18, 48.78),
        Triple("BY", 11.5754, 48.1371), Triple("BB", 13.405, 52.52),
        Triple("BB", 13.0607, 52.3968), Triple("TH", 11.03, 50.9784),
        Triple("SN", 13.737, 51.05), Triple("ST", 11.97, 51.48),
        Triple("MV", 12.1, 54.092)
    )
    check(sites.map { it.first }.toSet() == AerialProvider.sources.keys)
    for ((code, lon, lat) in sites) {
        for (z in 14..18) {
            val t = tile(lon, lat, z)
            check(AerialTile.parse("/dop1/$z/${t.x}/${t.y}.png") == t)
            val pieces = index.select(t)
            check(pieces.any { it.code == code }) { "$code $z ${pieces.map { it.code }}" }
            check(pieces.sumOf { it.area } <= 512 * 512 + 1.0)
            if (z >= 17) check(pieces.single().paths.isEmpty()) { "$code $z" }
            val url = AerialProvider.sources.getValue(code).image(t)
            check(url.startsWith("https://") && "&WIDTH=512&HEIGHT=512&CRS=EPSG:3857&BBOX=" in url)
            check(("&TIME=2026" in url) == (code == "HH"))
            val b = t.bounds.split(",").map { it.toDouble() }
            check(abs(b[2] - b[0] - (b[3] - b[1])) < 1e-5)
        }
    }
    for (t in listOf(tile(2.35, 48.85), tile(9.98, 56.15), tile(8.54, 47.37),
        tile(14.44, 50.07), tile(6.75, 53.95))) check(index.select(t).isEmpty())
    for (path in listOf("/dop1/19/0/0.png", "/dop1/14/16384/0.png", "/dop1/16/-1/0.png",
        "/dop1/17/1/1.png?x=3", "/dop1/12/0/0.png", "/other/17/0/0.png")) {
        check(AerialTile.parse(path) == null)
    }
    // Berlin is a hole in the Brandenburg polygon, but served by the
    // same provider. Bremen is a different provider inside Lower Saxony.
    val crossing = (0..100).map { tile(8.53 + it * .005, 53.076, 15) }.distinct()
    val border = crossing.map { index.select(it) }.filter { it.size > 1 }
    check(border.isNotEmpty())
    for (pieces in border) {
        check(pieces.map { it.code }.toSet() == setOf("HB", "NI"))
        check(abs(pieces.sumOf { it.area } - 512 * 512) < 1.0)
        check(pieces.all { p -> p.paths.isNotEmpty() &&
            p.paths.all { path -> path.all { it in -.01f..512.01f } } })
    }
    println("Verified ${sites.size} sites at 5 levels, 5 exterior tiles, ${border.size} border tiles, 6 bad paths")
}
