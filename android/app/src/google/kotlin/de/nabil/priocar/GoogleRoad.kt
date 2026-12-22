package de.nabil.priocar

import android.content.Context
import android.content.res.Configuration
import android.graphics.PointF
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
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.Marker
import com.google.android.gms.maps.model.MapColorScheme
import com.google.android.gms.maps.model.MarkerOptions
import kotlin.math.roundToInt

/** Google Maps surface for free driving after Navigation SDK activation. */
class GoogleRoad(context: Context, private val events: RoadEvents) : RoadSurface {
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
    private val gesturing: Boolean get() = host.gestures?.active == true
    private var positioned = false
    private var ahead = false
    private var padding = 0
    private var bottomPadding = 0

    private val icons = RoadIcons(context)
    private val descriptors = LruCache<String, BitmapDescriptor>(64)
    private class Pin(var data: RoadPin, val marker: Marker) {
        var renderedPoint: LatLng? = null
        var renderedRotation = Float.NaN
        private var visible = true
        fun show(value: Boolean) {
            if (value == visible) return
            marker.isVisible = value
            visible = value
        }
    }
    private val markers = mutableMapOf<String, Pin>()
    private val avatar = RoadAvatar(host, events, ::snapshot, ::orbit, ::refresh) { visible ->
        guarded { markers["car"]?.show(visible) }
    }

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
                    guarded {
                        map?.let { position(it); updateCar(it) }
                        avatar.ready()
                    }
                }
                surface.onCreate(null)
                surface.getMapAsync { ready -> guarded { attach(ready) } }
            }
        }
    }

    private fun fail() {
        if (failed || destroyed) return
        failed = true
        avatar.pause()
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
        ready.mapColorScheme = MapColorScheme.FOLLOW_SYSTEM
        ready.isBuildingsEnabled = true
        ready.isTrafficEnabled = true
        ready.uiSettings.apply {
            isMapToolbarEnabled = false
            isMyLocationButtonEnabled = false
            isZoomControlsEnabled = false
            isCompassEnabled = false
        }
        ready.setOnMarkerClickListener { true }
        host.gestures = RoadGestures(host, events, {
            var pose: RoadGestures.Pose? = null
            guarded {
                if (positioned) ready.cameraPosition.let {
                    pose = RoadGestures.Pose(it.zoom.toDouble(), it.bearing.toDouble(), it.tilt.toDouble())
                }
            }
            pose
        }) {
            pendingCamera = null
            movingTo = null
            avatar.gesture()
        }
        ready.setOnCameraMoveStartedListener { reason ->
            if (reason == GoogleMap.OnCameraMoveStartedListener.REASON_GESTURE) guarded {
                host.gestures?.begin()
                movingTo = null
                updateCar(ready)
            }
        }
        ready.setOnCameraMoveListener {
            guarded {
                host.gestures?.moving()
                updateCar(ready)
            }
        }
        ready.setOnCameraIdleListener {
            guarded {
                host.gestures?.idle()
                movingTo = null
                if (!avatar.active) avatar.ready()
                updateCar(ready)
            }
        }
        latest?.let { paint(ready, it) }
    }

    override fun render(frame: RoadFrame) {
        guarded {
            latest = frame
            avatar.accept(frame)
            // A data-only frame can arrive before getMapAsync or the first layout.
            if (avatar.active) {
                pendingCamera = null
                frame.camera?.let { ahead = it.ahead }
            } else if (!gesturing && frame.camera != null) {
                pendingCamera = frame.camera
            }
            map?.let { paint(it, frame) }
        }
    }

    private fun paint(ready: GoogleMap, frame: RoadFrame) {
        position(ready)
        avatar.ready()
        val ids = HashSet<String>(frame.pins.size)
        for (pin in frame.pins) {
            ids.add(pin.id)
            val current = markers[pin.id]
            if (current == null) {
                val options = MarkerOptions().position(pin.point.coords()).flat(false)
                    .anchor(.5f, pin.anchor.y)
                    .icon(icon(pin.icon)).zIndex(pin.level.toFloat()).rotation(pin.rotation.toFloat())
                val marker = ready.addMarker(options) ?: continue
                markers[pin.id] = Pin(pin, marker)
            } else if (current.data != pin) {
                val old = current.data
                val marker = current.marker
                if (old.icon != pin.icon) {
                    marker.setIcon(icon(pin.icon))
                    marker.setAnchor(.5f, pin.anchor.y)
                }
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

    private fun snapshot(): MapAim? {
        if (!positioned || gesturing) return null
        var result: MapAim? = null
        guarded {
            val camera = map?.cameraPosition ?: return@guarded
            val point = camera.target
            result = MapAim(RoadPoint(point.latitude, point.longitude), camera.zoom.toDouble(),
                camera.bearing.toDouble(), camera.tilt.toDouble(), padding.toDouble(), bottomPadding.toDouble())
        }
        return result
    }

    private fun applyPadding(ready: GoogleMap, top: Int, bottom: Int) {
        if (padding == top && bottomPadding == bottom) return
        ready.setPadding(0, top, 0, bottom)
        padding = top
        bottomPadding = bottom
    }

    private fun orbit(aim: MapAim) = guarded {
        val ready = map ?: return@guarded
        movingTo = null
        applyPadding(ready, aim.top.roundToInt(), aim.bottom.roundToInt())
        val position = CameraPosition.Builder().target(aim.point.coords()).zoom(aim.zoom.toFloat())
            .bearing(aim.bearing.toFloat()).tilt(aim.tilt.toFloat()).build()
        ready.moveCamera(CameraUpdateFactory.newCameraPosition(position))
        updateCar(ready)
    }

    private fun position(ready: GoogleMap) {
        val surface = native ?: return
        if (surface.width == 0 || surface.height == 0 || gesturing || avatar.active) return
        val command = pendingCamera
        if (command != null) ahead = command.ahead
        // The camera is centered in the unpadded area. Leave the logo at bottom left.
        val top = if (ahead) (surface.height * .38f).roundToInt() else 0
        applyPadding(ready, top, 0)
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

    private fun refresh() = guarded { map?.let(::updateCar) }

    private fun updateCar(ready: GoogleMap) {
        fun project(point: LatLng): PointF {
            val pixel = ready.projection.toScreenLocation(point)
            return PointF(pixel.x.toFloat(), pixel.y.toFloat())
        }
        val lamp = markers["light"]
        val pixel = if (avatar.selected && lamp != null && !avatar.docked) {
            project(lamp.data.point.coords())
        } else null
        val promoted = avatar.light(lamp?.data, pixel)
        lamp?.show(!promoted)
        val car = markers["car"] ?: return
        val camera = ready.cameraPosition
        // Keep the billboard facing the actual heading throughout map rotation.
        val angle = car.data.rotation.toFloat() - camera.bearing
        val point = if (!gesturing && movingTo == car.data.point) camera.target else car.data.point.coords()
        if (avatar.selected) {
            val night = host.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
            avatar.place(project(point), camera.bearing.toDouble(), camera.tilt.toDouble(),
                night == Configuration.UI_MODE_NIGHT_YES, camera.zoom.toDouble(), google = true)
        }
        car.show(!avatar.hasPixels)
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

    override fun start() = guarded { native?.onStart() }
    override fun resume() = guarded {
        native?.onResume()
        avatar.resume()
        map?.let(::updateCar)
    }
    override fun pause() = guarded(cleanup = true) {
        host.gestures?.reset()
        avatar.pause()
        native?.onPause()
    }
    override fun stop() = guarded(cleanup = true) { native?.onStop() }
    override fun lowMemory() {
        descriptors.evictAll()
        guarded { native?.onLowMemory() }
    }

    override fun destroy() {
        if (destroyed) return
        host.gestures?.reset()
        host.gestures = null
        avatar.dispose()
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
