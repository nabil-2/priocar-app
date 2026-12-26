package de.nabil.priocar

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.time.Year
import java.util.concurrent.Executors
import org.maplibre.android.maps.MapLibreMap
import kotlin.math.*

/** Attribution follows the visible map, including a manual pan away from
 * GPS. Only source names cross the platform channel. No network activity. */
internal class AerialCredit(context: Context, private val publish: (String) -> Unit) {
    private val app = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private var next = 0L
    private var last: Area? = null
    private var current = ""
    private var generation = 0
    private var busy = false
    private data class Area(val z: Int, val west: Int, val north: Int, val east: Int, val south: Int)
    private companion object {
        val worker = Executors.newSingleThreadExecutor { job ->
            Thread(job, "PrioCar aerial credits").apply { isDaemon = true }
        }
    }

    /** Clearing the layer must not trigger map events in standard mode. */
    fun reset() {
        generation++
        current = ""
        last = null
        next = 0L
    }

    fun update(map: MapLibreMap, zoom: Double, idle: Boolean = false) {
        val now = SystemClock.uptimeMillis()
        if (busy || (!idle && now < next)) return
        next = now + 800
        val area = if (zoom < 13.0) null else {
            val b = map.projection.visibleRegion.latLngBounds
            if (b.longitudeEast < 5.7 || b.longitudeWest > 15.2 ||
                b.latitudeNorth < 47.15 || b.latitudeSouth > 55.2) null else {
                // Use the nearest covering grid squares. A border cell
                // can credit a neighbour slightly before it is in view.
                val z = (zoom.toInt() - 1).coerceIn(11, 16)
                val n = 1 shl z
                fun x(lon: Double) = floor((lon + 180) * n / 360).toInt()
                fun y(lat: Double) = floor((1 - asinh(tan(Math.toRadians(lat))) / PI) * n / 2).toInt()
                Area(z, x(b.longitudeWest), y(b.latitudeNorth), x(b.longitudeEast), y(b.latitudeSouth))
            }
        }
        if (last == area) return
        last = area
        if (area == null || area.east - area.west !in 0..5 || area.south - area.north !in 0..5) {
            deliver("")
            return
        }
        val stamp = generation
        busy = true
        worker.execute {
            val credit = runCatching {
                val grid = AerialTiles.grid(app)
                val codes = linkedSetOf<String>()
                for (x in area.west..area.east) for (y in area.north..area.south) {
                    for (piece in grid.select(AerialTile(area.z, x, y))) codes.add(piece.code)
                }
                codes.sorted().map {
                    val credit = AerialProvider.sources.getValue(it).credit
                    when (it) {
                        "MV" -> "$credit ${Year.now().value}"
                        "HB", "BHV", "SL", "NI", "BW", "RP" -> "$credit (${Year.now().value})"
                        else -> credit
                    }
                }.distinct().joinToString(" · ")
            }.getOrDefault("")
            main.post {
                busy = false
                if (generation == stamp) deliver(credit)
            }
        }
    }

    private fun deliver(value: String) {
        if (current == value) return
        current = value
        publish(value)
    }
}
