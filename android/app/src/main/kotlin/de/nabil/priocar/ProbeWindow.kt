package de.nabil.priocar

import kotlin.math.ceil

/** Elapsed-realtime milliseconds only. A callback with no trustworthy
 * measurement clock must not create an interval or a latency sample. */
internal class ProbeWindow(val start: Long, private val duration: Long = 60_000L, antenna: Double? = null) {
    val position = PositionCheck(antenna)
    val end = start + duration
    private val rows = linkedMapOf<String, Stream>()
    private class Stream {
        var status = "waiting"
        var callbacks = 0
        var invalid = 0
        var repeated = 0
        var stale = 0
        var gaps = 0
        var latest = 0L
        val latencies = mutableListOf<Long>()
        val intervals = mutableListOf<Long>()
    }

    private fun row(name: String) = rows.getOrPut(name) { Stream() }

    fun copyState(from: String, to: String) { row(to).status = row(from).status }

    fun state(key: String, status: String) {
        row(key).status = status
    }

    fun record(key: String, stamp: Long, receipt: Long, maxAge: Long = 2_000L) {
        if (receipt !in start..end) return
        val stream = row(key)
        stream.callbacks++
        stream.status = "seen"
        if (stamp <= 0L || stamp > receipt) {
            stream.invalid++
            return
        }
        if (stamp <= stream.latest) {
            stream.repeated++
            return
        }
        if (stream.latencies.size >= 4096) {
            stream.status = "limit"
            return
        }
        val age = receipt - stamp
        if (age > maxAge) stream.stale++
        if (stream.latest >= start && stamp >= start && stream.latest > 0) {
            val step = stamp - stream.latest
            stream.intervals.add(step)
            if (step > maxAge) stream.gaps++
        }
        stream.latest = stamp
        stream.latencies.add(age)
    }

    fun snapshot(now: Long): Map<String, Any> {
        val elapsed = (now - start).coerceIn(0L, duration)
        return mapOf(
            "position" to position.snapshot(now),
            "elapsed" to elapsed, "duration" to duration,
            "rows" to rows.map { (id, s) ->
                val gaps = s.intervals.sorted()
                val lag = s.latencies.sorted()
                fun p95(values: List<Long>): Long? = values.getOrNull(ceil(values.size * .95).toInt() - 1)
                fun median(values: List<Long>): Double? = if (values.isEmpty()) null else
                    (values[(values.size - 1) / 2] + values[values.size / 2]) / 2.0
                mapOf(
                    "id" to id, "status" to s.status, "callbacks" to s.callbacks,
                    "timed" to lag.size, "invalid" to s.invalid, "repeated" to s.repeated,
                    "stale" to s.stale, "gaps" to s.gaps,
                    "interval" to median(gaps), "interval95" to p95(gaps),
                    "latency" to median(lag), "latency95" to p95(lag)
                )
            }
        )
    }
}
