package de.nabil.priocar

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.LruCache
import android.view.View
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.MapView
import com.google.android.gms.maps.model.BitmapDescriptor
import com.google.android.gms.maps.model.BitmapDescriptorFactory
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.JointType
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.Marker
import com.google.android.gms.maps.model.MarkerOptions
import com.google.android.gms.maps.model.Polyline
import com.google.android.gms.maps.model.PolylineOptions
import com.google.android.gms.maps.model.RoundCap
import kotlin.math.roundToInt

/** Google Maps implementation for builds with an Android Maps SDK key. */
class NativeRoad(context: Context, private val events: RoadEvents) : RoadSurface {
    private val host = RoadTouch(context) { x, y ->
        guarded {
            map?.projection?.fromScreenLocation(android.graphics.Point(x.toInt(), y.toInt()))?.let {
                events.choose(it.latitude, it.longitude)
            }
        }
    }
    override val view: View get() = host
    private var native: MapView? = null
    private var map: GoogleMap? = null
    private var destroyed = false
    private var failed = false
    private var latest: RoadFrame? = null
    private var pendingCamera: RoadCamera? = null
    private var movingTo: RoadPoint? = null
    private var gesturing = false
    private var positioned = false
    private var ahead = false
    private var padding = 0

    private val density = context.resources.displayMetrics.density
    private val icons = RoadIcons(context)
    private val descriptors = LruCache<String, BitmapDescriptor>(64)
    private class Pin(var data: RoadPin, val marker: Marker) {
        var renderedPoint: LatLng? = null
        var renderedRotation = Float.NaN
    }
    private val markers = mutableMapOf<String, Pin>()
    private val approach = RouteLine()
    private val remainder = RouteLine()

    init {
        guarded {
            if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context)
                != ConnectionResult.SUCCESS) {
                fail()
            } else {
                val surface = MapView(context)
                native = surface
                host.addView(surface)
                surface.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
                    guarded { map?.let { position(it) } }
                }
                surface.onCreate(null)
                surface.getMapAsync { ready -> guarded { attach(ready) } }
            }
        }
    }

    private fun fail() {
        if (failed || destroyed) return
        failed = true
        // The channel may still be under construction when Play services is missing.
        Handler(Looper.getMainLooper()).post { if (!destroyed) events.failure() }
    }

    private inline fun guarded(cleanup: Boolean = false, block: () -> Unit) {
        if (destroyed || (failed && !cleanup)) return
        try {
            block()
        } catch (_: RuntimeException) {
            fail()
        } catch (_: LinkageError) {
            fail()
        }
    }

    private fun attach(ready: GoogleMap) {
        map = ready
        ready.isBuildingsEnabled = true
        ready.uiSettings.apply {
            isMapToolbarEnabled = false
            isMyLocationButtonEnabled = false
            isZoomControlsEnabled = false
            isCompassEnabled = false
        }
        ready.setOnMarkerClickListener { true }
        ready.setOnCameraMoveStartedListener { reason ->
            if (reason == GoogleMap.OnCameraMoveStartedListener.REASON_GESTURE) guarded {
                gesturing = true
                pendingCamera = null
                movingTo = null
                updateCar(ready)
                events.gesture()
            }
        }
        ready.setOnCameraMoveListener { guarded { updateCar(ready) } }
        ready.setOnCameraIdleListener {
            guarded {
                gesturing = false
                movingTo = null
                updateCar(ready)
            }
        }
        latest?.let { paint(ready, it) }
    }

    override fun render(frame: RoadFrame) {
        guarded {
            latest = frame
            // A data-only frame can arrive before getMapAsync or the first layout.
            if (!gesturing && frame.camera != null) pendingCamera = frame.camera
            map?.let { paint(it, frame) }
        }
    }

    private fun paint(ready: GoogleMap, frame: RoadFrame) {
        position(ready)
        // During normal travel only the projected start point changes.
        val route = frame.route
        approach.update(ready, route.subList(0, minOf(2, route.size)))
        remainder.update(ready, if (route.size > 2) route.subList(1, route.size) else emptyList())
        val ids = HashSet<String>(frame.pins.size)
        for (pin in frame.pins) {
            ids.add(pin.id)
            val current = markers[pin.id]
            if (current == null) {
                val options = MarkerOptions().position(pin.point.coords()).anchor(.5f, .5f)
                    .icon(icon(pin.icon)).zIndex(pin.level.toFloat()).rotation(pin.rotation.toFloat())
                val marker = ready.addMarker(options) ?: continue
                markers[pin.id] = Pin(pin, marker)
            } else if (current.data != pin) {
                val old = current.data
                val marker = current.marker
                if (old.icon != pin.icon) marker.setIcon(icon(pin.icon))
                if (old.level != pin.level) marker.zIndex = pin.level.toFloat()
                if (pin.id != "car") {
                    if (old.point != pin.point) marker.position = pin.point.coords()
                    if (old.rotation != pin.rotation) marker.rotation = pin.rotation.toFloat()
                }
                current.data = pin
            }
        }
        val entries = markers.iterator()
        while (entries.hasNext()) {
            val entry = entries.next()
            if (entry.key !in ids) {
                entry.value.marker.remove()
                entries.remove()
            }
        }
        updateCar(ready)
    }

    private fun position(ready: GoogleMap) {
        val surface = native ?: return
        if (surface.width == 0 || surface.height == 0 || gesturing) return
        val command = pendingCamera
        if (command != null) ahead = command.ahead
        // The camera is centered in the unpadded area. Leave the logo at bottom left.
        val top = if (ahead) (surface.height * .38f).roundToInt() else 0
        if (padding != top) {
            ready.setPadding(0, top, 0, 0)
            padding = top
        }
        if (command == null) return
        pendingCamera = null
        val next = CameraPosition.Builder().target(command.target.coords())
            .zoom(command.zoom.toFloat()).bearing(command.bearing.toFloat())
            .tilt(command.tilt.coerceIn(0.0, 90.0).toFloat()).build()
        val move = CameraUpdateFactory.newCameraPosition(next)
        if (command.animate && positioned) {
            movingTo = command.target
            ready.animateCamera(move, 410, null)
        } else {
            movingTo = null
            ready.moveCamera(move)
        }
        if (!positioned) {
            positioned = true
            ready.setOnMapLoadedCallback { if (!failed && !destroyed) events.loaded() }
        }
    }

    private fun updateCar(ready: GoogleMap) {
        val car = markers["car"] ?: return
        val camera = ready.cameraPosition
        // Keep the billboard facing the actual heading throughout map rotation.
        val angle = car.data.rotation.toFloat() - camera.bearing
        val point = if (movingTo == car.data.point) camera.target else car.data.point.coords()
        if (car.renderedRotation != angle) {
            car.marker.rotation = angle
            car.renderedRotation = angle
        }
        if (car.renderedPoint != point) {
            car.marker.position = point
            car.renderedPoint = point
        }
    }

    private fun RoadPoint.coords() = LatLng(lat, lon)
    private fun icon(name: String): BitmapDescriptor = descriptors.get(name)
        ?: BitmapDescriptorFactory.fromBitmap(icons.get(name)).also { descriptors.put(name, it) }

    private inner class RouteLine {
        private var previous: List<RoadPoint> = emptyList()
        private var lines = emptyList<Polyline>()

        fun update(map: GoogleMap, points: List<RoadPoint>) {
            if (previous == points) return
            previous = points
            if (points.size < 2) {
                lines.forEach { it.remove() }
                lines = emptyList()
                return
            }
            val path = points.map { it.coords() }
            if (lines.isEmpty()) {
                fun line(color: Int, width: Float, z: Float) = map.addPolyline(
                    PolylineOptions().addAll(path).color(color).width(width * density).zIndex(z)
                        .jointType(JointType.ROUND).startCap(RoundCap()).endCap(RoundCap())
                )
                lines = listOf(line(0xff103f94.toInt(), 9f, 0f), line(0xff267bff.toInt(), 5.5f, 1f))
            } else {
                lines.forEach { it.points = path }
            }
        }
    }

    override fun start() = guarded { native?.onStart() }
    override fun resume() = guarded { native?.onResume() }
    override fun pause() = guarded(cleanup = true) { native?.onPause() }
    override fun stop() = guarded(cleanup = true) { native?.onStop() }
    override fun lowMemory() {
        descriptors.evictAll()
        guarded { native?.onLowMemory() }
    }

    override fun destroy() {
        if (destroyed) return
        guarded(cleanup = true) { native?.onDestroy() }
        destroyed = true
        map = null
        latest = null
        pendingCamera = null
        markers.clear()
        descriptors.evictAll()
        native = null
        host.removeAllViews()
    }
}
