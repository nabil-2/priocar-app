package de.nabil.priocar

import kotlin.math.*

/** Rectangles never wrap across the date line. Coordinates are WGS84. */
internal data class MapBounds(val south: Double, val west: Double, val north: Double, val east: Double) {
    companion object {
        fun from(args: Map<*, *>) = MapBounds(args.number("south"), args.number("west"),
            args.number("north"), args.number("east"))
    }

    init {
        require(south >= -85 && south < north && north <= 85 &&
                west >= -180 && west < east && east <= 180) { "Bitte einen zusammenhängenden Ausschnitt wählen." }
        val lonScale = cos(Math.toRadians(min(abs(south), abs(north))))
        require((north - south) * 111.32 <= 150 && (east - west) * lonScale * 111.32 <= 150 && tileCount() <= 60_000) {
            "Ausschnitt zu groß. Bitte näher heranzoomen."
        }
    }

    fun tileCount(): Long = (0..14).sumOf { z ->
        val n = 1 shl z
        fun x(lon: Double) = floor((lon + 180) * n / 360).toInt().coerceIn(0, n - 1)
        fun y(lat: Double) = floor((1 - asinh(tan(Math.toRadians(lat))) / PI) * n / 2)
            .toInt().coerceIn(0, n - 1)
        (x(east) - x(west) + 1L) * (y(south) - y(north) + 1L)
    }

    fun values() = mapOf("south" to south, "north" to north, "west" to west, "east" to east)
    fun contains(lat: Double, lon: Double) = lat in south..north && lon in west..east

    /** RD5 uses the southwest corner of a 5° square, including west of Greenwich. */
    fun segments(): Set<String> {
        fun grid(n: Double) = floor(n / 5).toInt() * 5
        val names = mutableSetOf<String>()
        for (x in grid(west)..grid(east) step 5) for (y in grid(south)..grid(north) step 5) {
            names += (if (x < 0) "W" else "E") + abs(x) + "_" + (if (y < 0) "S" else "N") + abs(y)
        }
        return names
    }

    /** Parameter interval of a road edge inside this map. An edge can cross two
     * touching downloads, or cross a gap with no intermediate shape point. */
    fun clip(a: RoadPoint, b: RoadPoint): ClosedFloatingPointRange<Double>? {
        var enter = 0.0
        var leave = 1.0
        fun axis(u: Double, v: Double, low: Double, high: Double): Boolean {
            if (u == v) return u in low..high
            val t = (low - u) / (v - u)
            val s = (high - u) / (v - u)
            enter = max(enter, min(s, t))
            leave = min(leave, max(s, t))
            return enter <= leave
        }
        if (!axis(a.lat, b.lat, south, north) || !axis(a.lon, b.lon, west, east)) return null
        return enter..leave
    }
}

internal fun Map<*, *>.number(key: String) = (get(key) as? Number)?.toDouble()
    ?.takeIf { it.isFinite() } ?: throw IllegalArgumentException("Ungültige Koordinaten.")

internal fun List<MapBounds>.covers(a: RoadPoint, b: RoadPoint): Boolean {
    if (any { it.contains(a.lat, a.lon) && it.contains(b.lat, b.lon) }) return true
    var through = 0.0
    for (part in mapNotNull { it.clip(a,b) }.sortedBy { it.start }) {
        if (part.start > through + 1e-10) return false
        through = max(through, part.endInclusive)
        if (through >= 1.0) return true
    }
    return false
}
