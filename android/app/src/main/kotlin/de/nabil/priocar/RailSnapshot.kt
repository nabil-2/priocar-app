package de.nabil.priocar

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.concurrent.CancellationException
import java.util.zip.CRC32
import java.util.zip.ZipFile

/** Validates the unmodified GTFS.de rv_free download, never extracts a path.
 * The worker pins HTTPS origin, enforces the transport limit and publishes
 * only after this check. Calendar dates refer to Berlin, not device time. */
internal object RailSnapshot {
    private const val MIB = 1024L * 1024
    private val files = setOf(
        "agency", "feed_info", "stops", "routes", "calendar",
        "calendar_dates", "trips", "stop_times", "attributions"
    ).map { "$it.txt" }.toSet()
    private val weekdays = listOf(
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"
    )
    private val dateFormat = DateTimeFormatter.BASIC_ISO_DATE
    private fun date(value: String): LocalDate {
        require(value.length == 8)
        return LocalDate.parse(value, dateFormat)
    }

    private fun poll(cancelled: () -> Boolean) {
        if (cancelled() || Thread.currentThread().isInterrupted) {
            throw CancellationException("Rail validation cancelled")
        }
    }

    // Bound the central directory before ZipFile can allocate an index.
    // rv_free uses a single ordinary ZIP, no comment, ZIP64 or extra disks.
    private fun directory(input: File) {
        require(input.isFile && input.length() in 22..16 * MIB)
        RandomAccessFile(input, "r").use { f ->
            val end = ByteBuffer.allocate(22).order(ByteOrder.LITTLE_ENDIAN)
            f.seek(f.length() - 22)
            f.readFully(end.array())
            require(end.int == 0x06054b50 && end.int == 0)
            require(end.short.toInt() == files.size && end.short.toInt() == files.size)
            val length = end.int
            val offset = end.int
            require(length in 1..8192 && offset > 0 && offset.toLong() + length + 22 == f.length())
            require(end.short.toInt() == 0)
            val central = ByteBuffer.allocate(length).order(ByteOrder.LITTLE_ENDIAN)
            f.seek(offset.toLong())
            f.readFully(central.array())
            val names = mutableSetOf<String>()
            var expanded = 0L
            val local = ByteBuffer.allocate(30).order(ByteOrder.LITTLE_ENDIAN)
            repeat(files.size) {
                val pos = central.position()
                require(central.int == 0x02014b50)
                val flags = central.getShort(pos + 8).toInt()
                val method = central.getShort(pos + 10).toInt()
                val packed = central.getInt(pos + 20)
                val size = central.getInt(pos + 24)
                val nameSize = central.getShort(pos + 28).toInt()
                val extra = central.getShort(pos + 30).toInt()
                val comment = central.getShort(pos + 32).toInt()
                val start = central.getInt(pos + 42)
                require(flags and 0x080e.inv() == 0 && method in setOf(0, 8))
                require(nameSize in 1..32 && extra >= 0 && comment >= 0 && start in 0 until offset)
                val name = ByteArray(nameSize)
                central.position(pos + 46)
                central.get(name)
                central.position(central.position() + extra + comment)
                val key = String(name, Charsets.US_ASCII)
                require(key in files && names.add(key)) { "Unexpected GTFS entry" }
                require(packed > 0 && size in 1..(if (key == "stop_times.txt") 80 else 8) * MIB)
                expanded += size
                require(expanded <= 96 * MIB)

                f.seek(start.toLong())
                f.readFully(local.array())
                require(local.getInt(0) == 0x04034b50 && local.getShort(6).toInt() == flags)
                require(local.getShort(8).toInt() == method && local.getShort(26).toInt() == nameSize)
                val localExtra = local.getShort(28).toInt()
                require(localExtra >= 0 && f.filePointer + nameSize + localExtra + packed <= offset)
                val path = ByteArray(nameSize)
                f.readFully(path)
                require(path.contentEquals(name)) { "Inconsistent GTFS path" }
                if (flags and 8 == 0) {
                    require(local.getInt(14) == central.getInt(pos + 16))
                    require(local.getInt(18) == packed && local.getInt(22) == size)
                }
            }
            require(!central.hasRemaining())
        }
    }

    // GTFS disallows embedded newlines. Reject ragged or malformed quoted
    // fields. Reuse the column array during the 1M+ stop_times rows.
    private class Row {
        private val index = HashMap<String, Int>()
        private val fields = Array(40) { "" }
        operator fun get(name: String): String = fields[index.getValue(name)]
        fun id(name: String) = get(name).also {
            require(it.length in 1..16 && it.all { c -> c.isLetterOrDigit() || c in "_-." })
        }

        fun parse(line: String): Boolean {
            var n = 0
            var start = 0
            while (true) {
                require(n < fields.size)
                var end = start
                if (line.getOrNull(start) == '"') {
                    val text = StringBuilder()
                    end++
                    while (true) {
                        val c = line[end++]
                        if (c == '"') {
                            if (line.getOrNull(end) != '"') break
                            end++
                        }
                        text.append(c)
                    }
                    require(end == line.length || line[end] == ',')
                    fields[n++] = text.toString()
                } else {
                    while (end < line.length && line[end] != ',') {
                        require(line[end] != '"')
                        end++
                    }
                    fields[n++] = line.substring(start, end)
                }
                if (end == line.length) break
                start = end + 1
            }
            if (index.isNotEmpty()) {
                require(n == index.size)
                return true
            }
            repeat(n) { require(fields[it].isNotEmpty() && index.put(fields[it], it) == null) }
            return false
        }
    }

    private class Feed(val zip: ZipFile, val cancelled: () -> Boolean) {
        private val line = ByteArray(16384)
        private val buffer = ByteArray(32768)

        fun rows(table: String, visit: (Row) -> Unit): Int {
            poll(cancelled)
            val entry = requireNotNull(zip.getEntry("$table.txt"))
            val crc = CRC32()
            val row = Row()
            var size = 0L
            var count = 0
            var pos = 0
            fun emit() {
                if (pos > 0 && line[pos - 1] == 13.toByte()) pos--
                require(pos > 0)
                val text = line.decodeToString(0, pos, throwOnInvalidSequence = true)
                require('\u0000' !in text && '\r' !in text)
                if (row.parse(text.removePrefix("\uFEFF"))) {
                    visit(row)
                    count++
                }
                pos = 0
            }
            zip.getInputStream(entry).use { stream ->
                while (true) {
                    poll(cancelled)
                    val n = stream.read(buffer)
                    if (n < 0) break
                    size += n
                    require(size <= entry.size)
                    crc.update(buffer, 0, n)
                    for (i in 0 until n) {
                        if (buffer[i] == 10.toByte()) emit() else {
                            require(pos < line.size)
                            line[pos++] = buffer[i]
                        }
                    }
                }
            }
            if (pos > 0) emit()
            require(count > 0 && size == entry.size && crc.value == entry.crc) { "Incomplete $table" }
            return count
        }
    }

    private fun Feed.services(today: LocalDate): Map<String, Int> {
        val days = listOf(today, today.plusDays(1))
        val masks = mutableMapOf<String, Int>()
        rows("calendar") { r ->
            val start = date(r["start_date"])
            val end = date(r["end_date"])
            require(start <= end && weekdays.all { r[it] == "0" || r[it] == "1" })
            var mask = 0
            days.forEachIndexed { i, d ->
                if (d in start..end && r[weekdays[d.dayOfWeek.value - 1]] == "1") {
                    mask = mask or (1 shl i)
                }
            }
            require(masks.size < 16000 && masks.put(r.id("service_id"), mask) == null)
        }
        // Some real services exist solely as additions in calendar_dates.
        val seen = HashSet<String>()
        rows("calendar_dates") { r ->
            val service = r.id("service_id")
            val day = date(r["date"])
            require(seen.size < 65000 && seen.add(service + "/" + r["date"])) { "Duplicate exception" }
            val type = r["exception_type"]
            require(type == "1" || type == "2") { "Invalid exception" }
            val index = days.indexOf(day)
            val bit = if (index >= 0) 1 shl index else 0
            val mask = masks[service] ?: 0
            masks[service] = if (type == "1") mask or bit else mask and bit.inv()
            require(masks.size <= 16000)
        }
        return masks
    }

    private enum class Station { TORNESCH, ELMSHORN, HAMBURG, OTHER }

    private fun Feed.stations(): Map<String, Station> {
        val stops = HashMap<String, Station>()
        val parents = HashSet<String>()
        rows("stops") { r ->
            val lat = r["stop_lat"].toDouble()
            val lon = r["stop_lon"].toDouble()
            require(lat in 40.0..60.0 && lon in -2.0..25.0 && r["stop_name"].isNotBlank())
            val group = r["parent_station"]
            if (group.isNotEmpty()) parents.add(r.id("parent_station"))
            val stop = when (r["stop_name"].substringBefore(',')) {
                "Tornesch" -> Station.TORNESCH
                "Elmshorn" -> Station.ELMSHORN
                else -> if (lat in 53.4..53.68 && lon in 9.75..10.25 &&
                    (r["location_type"] == "0" || r["location_type"].isEmpty())
                ) Station.HAMBURG else Station.OTHER
            }
            require(stops.size < 50000 && stops.put(r.id("stop_id"), stop) == null)
        }
        require(stops.size >= 12000 && stops.keys.containsAll(parents)) { "Missing stations" }
        require(stops.values.count { it == Station.HAMBURG } >= 60)
        return stops
    }

    private class Trip(val days: Int) {
        var sequence = -1
        var count = 0
        var hamburg = 0
        var previous: Station? = null
        var departure = 0
        var corridor = 0
    }

    private fun clock(value: String): Int {
        val end = value.length
        require(end in 7..8 && value[end - 6] == ':' && value[end - 3] == ':')
        fun digit(i: Int) = (value[i] - '0').also { require(it in 0..9) }
        val hour = if (end == 7) digit(0) else digit(0) * 10 + digit(1)
        val minute = digit(end - 5) * 10 + digit(end - 4)
        val second = digit(end - 2) * 10 + digit(end - 1)
        require(hour < 48 && minute < 60 && second < 60)
        return hour * 3600 + minute * 60 + second
    }

    private fun Feed.trains(today: LocalDate): Int {
        require(rows("feed_info") { r ->
            require(r["feed_publisher_url"].trimEnd('/') in setOf("http://gtfs.de", "https://gtfs.de")) {
                "Unexpected GTFS publisher"
            }
            require(r["feed_publisher_name"].contains("DELFI") && r["feed_lang"] == "de")
            val version = r["feed_version"]
            require(version.startsWith("latest-free-"))
            // The previous issue remains current before the morning release.
            require(date(version.removePrefix("latest-free-")) in today.minusDays(1)..today) { "GTFS issue date" }
        } == 1)
        rows("attributions") { require(it["organization_name"].isNotBlank()) }
        val agencies = HashSet<String>()
        rows("agency") { r ->
            require(r["agency_timezone"] == "Europe/Berlin")
            require(agencies.size < 2000 && agencies.add(r.id("agency_id")))
        }
        val routes = HashSet<String>()
        val supported = setOf("2", "100", "106", "109")
        rows("routes") { r ->
            require(r["route_type"] in supported && r["route_short_name"].isNotBlank())
            require(r["agency_id"] in agencies)
            require(routes.size < 5000 && routes.add(r.id("route_id")))
        }
        require(routes.size >= 300)
        val service = services(today)
        val stations = stations()
        val trips = HashMap<String, Trip>()
        rows("trips") { r ->
            require(r["route_id"] in routes && trips.size < 125000)
            val trip = Trip(service.getValue(r["service_id"]))
            require(trips.put(r.id("trip_id"), trip) == null)
        }
        require(trips.size >= 40000)
        val rules = setOf("", "0", "1", "2", "3")
        val n = rows("stop_times") { r ->
            val trip = trips.getValue(r["trip_id"])
            val station = stations.getValue(r["stop_id"])
            val sequence = r["stop_sequence"].toInt()
            require(sequence > trip.sequence && ++trip.count <= 1000)
            require(r["pickup_type"] in rules && r["drop_off_type"] in rules)
            val arrival = clock(r["arrival_time"])
            val departure = clock(r["departure_time"])
            if (station == Station.HAMBURG) trip.hamburg++
            if (sequence == trip.sequence + 1 && arrival - trip.departure in 60..1200) {
                if (station == Station.ELMSHORN && trip.previous == Station.TORNESCH) trip.corridor = 1
                if (station == Station.TORNESCH && trip.previous == Station.ELMSHORN) trip.corridor = 2
            }
            trip.previous = station
            trip.sequence = sequence
            trip.departure = departure
        }
        require(n >= 300000)
        // Reject feeds whose global counts mask a missing operating day,
        // truncated local network, or one missing direction at Koppeldamm.
        for (day in 1..2) {
            var active = 0
            var city = 0
            var north = 0
            var south = 0
            trips.values.forEach { trip ->
                require(trip.count >= 2)
                if (trip.days and day != 0) {
                    active++
                    if (trip.hamburg >= 2) city++
                    if (trip.corridor == 1) north++
                    if (trip.corridor == 2) south++
                }
            }
            require(active >= 15000 && city >= 500 && north >= 10 && south >= 10) {
                "Incomplete regional rail service"
            }
        }
        return trips.size
    }

    fun validate(input: File, nowMs: Long, cancelled: () -> Boolean): Int {
        poll(cancelled)
        directory(input)
        val today = Instant.ofEpochMilli(nowMs).atZone(ZoneId.of("Europe/Berlin")).toLocalDate()
        val count = ZipFile(input).use { zip ->
            require(zip.size() == files.size)
            Feed(zip, cancelled).trains(today)
        }
        poll(cancelled)
        return count
    }
}
