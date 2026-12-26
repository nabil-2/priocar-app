package de.nabil.priocar

import android.graphics.RectF
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import kotlin.math.*

/** A veto for guidance only. The app already owns both measured and
 * navigation locations. No coordinates are returned and no road is chosen
 * here. Use StreetTrack with its bounded cache and StreetMatch as-is. */
internal class StreetEvidence(private val roads: DisplayRoads) {
    private val track = StreetTrack()
    private var observed = 0L
    fun clear() { track.clear(); observed = 0L }

    fun check(map: MapLibreMap, density: Float, width: Int, height: Int, row: DoubleArray): Boolean? {
        val now = SystemClock.elapsedRealtime()
        if (now - observed > 2200L) clear()
        if (map.cameraPosition.zoom < 14 || map.style?.isFullyLoaded != true) return null
        val point = RoadPoint(row[0], row[1])
        val pixel = map.projection.toScreenLocation(LatLng(point.lat, point.lon))
        if (pixel.x !in 0f..width.toFloat() || pixel.y !in 0f..height.toFloat()) return null
        val scale = VehicleCamera.pixelsPerMetre(point.lat, map.cameraPosition.zoom + 1, density)
        if (!scale.isFinite() || scale <= 0) return null
        val r = (scale * (24 + 2 * row[3])).toFloat().coerceIn(18*density, 160*density)
        val fix = StreetMatch.Fix(point, row[4].takeIf { it >= 0 }, row[3], row[2], now)
        val located = track.resolve(fix) {
            StreetTrack.Area(roads.collect(map, RectF(pixel.x-r, pixel.y-r, pixel.x+r, pixel.y+r)), r/scale)
        }
        if (track.deferred) return null
        observed = now
        if (located == null) return false
        if (row.size == 5) return true
        // A confident different road also vetoes the planned lane.
        val distance = 111319.49 * hypot(located.lat - row[5],
            Math.IEEEremainder(located.lon - row[6], 360.0) * cos(Math.toRadians(point.lat)))
        return distance <= 6.5
    }
}

internal class StreetEvidenceChannel(messenger: BinaryMessenger) {
    companion object {
        private val views = java.util.WeakHashMap<NativeRoad, Boolean>()
        fun visible(view: NativeRoad, active: Boolean) {
            if (active) views[view] = true else views.remove(view)
        }
    }
    private val channel = MethodChannel(messenger, "priocar/street_evidence")
    init {
        channel.setMethodCallHandler { call, result ->
            val row = call.arguments as? DoubleArray
            if (call.method != "check" || row == null || row.size !in listOf(5, 7) ||
                row.any { !it.isFinite() } || row[0] !in -85.0..85.0 || row[1] !in -180.0..180.0) {
                result.notImplemented()
            } else {
                val answers = views.keys.toList().mapNotNull { view ->
                    runCatching { view.streetEvidence(row) }.getOrNull()
                }
                result.success(if (answers.isEmpty()) null else answers.all { it })
            }
        }
    }
    fun close() = channel.setMethodCallHandler(null)
}
