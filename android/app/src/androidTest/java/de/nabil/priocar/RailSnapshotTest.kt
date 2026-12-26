package de.nabil.priocar

import java.io.File
import java.io.RandomAccessFile
import java.time.Instant
import java.util.concurrent.CancellationException
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RailSnapshotTest {
    @get:Rule val folder = TemporaryFolder()
    private val now = Instant.parse("2026-12-26T10:00:00Z").toEpochMilli()

    // Two full traffic days. On Saturday the regular runs are removed
    // and service "special" runs solely by exception, as in rv_free.
    private fun fixture(
        special: String = "special,20261226,1",
        path: String = "attributions.txt",
        version: String = "latest-free-20261226",
        publisher: String = "http://gtfs.de",
        full: Boolean = true
    ): File {
        val file = folder.newFile()
        ZipOutputStream(file.outputStream().buffered()).use { z ->
            val w = z.bufferedWriter()
            fun table(name: String, text: String) {
                w.flush()
                z.putNextEntry(ZipEntry(name))
                w.appendLine(text)
            }
            table("feed_info.txt", "feed_publisher_name,feed_publisher_url,feed_lang,feed_version\n" +
                "\"gtfs.de, DELFI e.V.\",$publisher,de,$version")
            table(path, "organization_name\nDELFI")
            table("agency.txt", "agency_id,agency_timezone\na,Europe/Berlin")
            table("routes.txt", "agency_id,route_id,route_short_name,route_type")
            repeat(300) { w.appendLine("a,R$it,RB$it,2") }
            table("calendar.txt", "service_id,start_date,end_date,monday,tuesday,wednesday,thursday," +
                "friday,saturday,sunday\nregular,20261225,20261229,1,1,1,1,1,1,1")
            table("calendar_dates.txt", "service_id,date,exception_type\nregular,20261226,2\n$special")
            table("stops.txt", "stop_id,stop_name,parent_station,stop_lat,stop_lon,location_type\n" +
                "A,\"Tornesch, Test\",,53.69,9.71,0\nB,Elmshorn,,53.75,9.66,0")
            repeat(if (full) 12000 else 1) { w.appendLine("S$it,Halt $it,,53.55,10,0") }
            table("trips.txt", "trip_id,service_id,route_id")
            val size = if (full) 40000 else 1
            repeat(size) {
                val service = if (it < 20000) "regular" else "special"
                w.appendLine("T$it,$service,R${it % 300}")
            }
            table("stop_times.txt", "trip_id,arrival_time,departure_time,stop_id,stop_sequence,pickup_type,drop_off_type")
            repeat(size) { i ->
                val from = if (i % 2 == 0) "A" else "B"
                val to = if (i % 2 == 0) "B" else "A"
                w.appendLine("T$i,23:58:00,23:58:00,$from,0,,")
                w.appendLine("T$i,24:04:00,24:04:00,$to,1,,")
                for (j in 2..7) w.appendLine("T$i,24:1$j:00,24:1$j:00,S$j,$j,,")
            }
            w.flush()
        }
        return file
    }

    private fun rejected(file: File, reason: String? = null, at: Long = now) {
        try {
            RailSnapshot.validate(file, at) { false }
            throw AssertionError("Invalid rail feed accepted")
        } catch (e: Exception) {
            if (reason != null) assertEquals(reason, e.message)
            assertTrue(file.exists())
        }
    }

    @Test fun appliesExceptionsOverMidnightAndRequiresRealServiceBothDays() {
        val good = fixture()
        val length = good.length()
        assertEquals(40000, RailSnapshot.validate(good, now) { false })
        assertEquals(length, good.length())
        rejected(good, "GTFS issue date", now - 86400000L)
        rejected(good, "GTFS issue date", now + 2 * 86400000L)
        // The only trains remaining after Saturday's removal start Sunday.
        rejected(fixture(special = "special,20261227,1"), "Incomplete regional rail service")
    }

    @Test fun rejectsBadCalendarProvenanceOrWrongPathWithoutExtraction() {
        rejected(fixture(path = "bad/path.txt", full = false), "Unexpected GTFS entry")
        rejected(fixture(publisher = "https://gtfs.de.invalid", full = false), "Unexpected GTFS publisher")
        rejected(fixture(version = "latest-free-20260230", full = false))
        rejected(fixture(special = "regular,20261226,1", full = false), "Duplicate exception")
        rejected(fixture(special = "special,20261226,3", full = false), "Invalid exception")
        rejected(fixture(full = false), "Missing stations")
        assertTrue(folder.root.listFiles()!!.all { it.isFile })
    }

    @Test fun rejectsTruncationSizeAndLocalHeaderMismatch() {
        val input = fixture(full = false)
        RandomAccessFile(input, "rw").use { f ->
            f.seek(30)
            f.writeByte('X'.code)
            rejected(input, "Inconsistent GTFS path")
            f.seek(30)
            f.writeByte('f'.code)
            f.setLength(f.length() - 3)
            rejected(input)
            f.setLength((16L shl 20) + 1)
            rejected(input)
        }
    }

    @Test fun propagatesCancellationBeforeAndDuringRead() {
        val f = fixture(full = false)
        for (limit in listOf(1, 7)) {
            var calls = 0
            try {
                RailSnapshot.validate(f, now) { ++calls == limit }
                throw AssertionError("Cancellation ignored")
            } catch (_: CancellationException) {
                assertEquals(limit, calls)
            }
        }
    }
}
