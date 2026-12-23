package de.nabil.priocar

import android.content.Context
import android.graphics.PointF
import android.graphics.Rect
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression.get
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.tile.TileOperation
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point

// A GeoJSON source is parsed off the UI thread. A change to an unknown phase
// must replace the lit lamp without waiting for map symbols to be placed again.
internal class RoadLight(context: Context, private val icons: RoadIcons) {
    val view = ImageView(context).apply { visibility = View.INVISIBLE }
    var pin: RoadPin? = null
        private set

    fun update(next: RoadPin?) {
        if (pin == next) return
        if (next == null) {
            view.visibility = View.INVISIBLE
            view.setImageDrawable(null)
        } else if (pin?.icon != next.icon) {
            view.setImageBitmap(icons.get(next.icon))
        }
        pin = next
    }

    fun place(pixel: PointF) {
        val image = view.drawable ?: return
        if (!pixel.x.isFinite() || !pixel.y.isFinite()) {
            view.visibility = View.INVISIBLE
            return
        }
        view.x = pixel.x - image.intrinsicWidth / 2f
        view.y = pixel.y - image.intrinsicHeight / 2f
        view.visibility = View.VISIBLE
    }
}

/** The key-free renderer uses perspective vector geometry and upright labels. */
class NativeRoad(
    context: Context,
    private val events: RoadEvents,
    private var night: Boolean = false,
    initialCamera: RoadCamera? = null
) : RoadSurface {
    private val host = RoadTouch(context) { x, y ->
        map?.projection?.fromScreenLocation(android.graphics.PointF(x, y))?.let {
            events.choose(it.latitude, it.longitude)
        }
    }
    override val view: View get() = host
    private val surface: MapView
    private val car = ImageView(context)
    private val icons = RoadIcons(context)
    private val light = RoadLight(context, icons)
    private var map: MapLibreMap? = null
    private var style: Style? = null
    private var headlights: FacadeGlow? = null
    private var destroyed = false
    private var placed = false
    private val motion = CameraMotion(host, ::move)
    private var resumeCommand = false
    private var camera: RoadCamera? = initialCamera
    private val viewport = Rect()
    private var latest: RoadFrame? = null
    private var driver: RoadPin? = null
    private val phone = initialCamera == null
    internal val avatar = RoadAvatar(host, events, ::snapshot, ::move, ::placeOverlays) { visible ->
        car.visibility = if (visible && driver != null) View.VISIBLE else View.INVISIBLE
    }
    private var pins = emptyList<RoadPin>()
    private val images = mutableSetOf<String>()
    private var start = RouteLine("approach")
    private var rest = RouteLine("rest")
    private var styleRevision = 0
    private val daylight by lazy {
        host.context.assets.open("road-style.json").bufferedReader().use { it.readText() }
    }
    private var ready = false

    init {
        MapLibre.getInstance(context.applicationContext)
        OfflineTiles.prepareMap(context.applicationContext)
        surface = MapView(context, MapLibreMapOptions.createFromAttributes(context)
            .textureMode(true).compassEnabled(false).logoEnabled(false)
            .attributionEnabled(false).foregroundLoadColor(if (night) 0xff172332.toInt() else 0xffe6edf2.toInt())
            .camera(CameraPosition.Builder().target(initialCamera?.target?.let {
                LatLng(it.lat, it.lon)
            } ?: LatLng(53.54753,9.98738)).zoom(13.0).build()))
        host.addView(surface)
        host.addView(light.view, FrameLayout.LayoutParams(-2,-2))
        car.visibility = View.INVISIBLE
        host.addView(car, FrameLayout.LayoutParams(-2,-2))
        surface.addOnDidFailLoadingMapListener { if (!destroyed) events.failure() }
        surface.addOnTileActionListener { action, _, _, _, _, _, source ->
            if (!ready && source == "streets" && action == TileOperation.EndParse) {
                surface.post {
                    if (!destroyed && !ready) {
                        ready = true
                        events.loaded()
                    }
                }
            }
        }
        surface.addOnLayoutChangeListener { _, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
            if (!destroyed && (bottom-top != oldBottom-oldTop || right-left != oldRight-oldLeft)) {
                // The destination panel can resize the surface just after a
                // camera request. Keep the current flight and update its insets.
                if (!avatar.active) camera?.let { position(it.copy(animate = true)) }
                avatar.ready()
                placeOverlays()
            }
        }
        surface.onCreate(null)
        surface.getMapAsync { road ->
            if (destroyed) return@getMapAsync
            map = road
            road.setMinZoomPreference(2.0)
            road.setMaxZoomPreference(23.5)
            road.setMaxPitchPreference(60.0)
            road.gesturesManager.standardGestureDetector.setIsLongpressEnabled(false)
            if (phone) {
                road.uiSettings.isTiltGesturesEnabled = false
                host.readTiltPose = { if (avatar.active) null else snapshot() }
                host.previewTilt = { if (!avatar.active) move(it) }
                host.commitTilt = { degrees ->
                    if (!avatar.active) {
                        resumeCommand = false
                        camera = camera?.copy(tilt = degrees)
                        events.tilt(degrees)
                    }
                }
                host.interruptMotion = {
                    resumeCommand = motion.running
                    motion.cancel()
                }
                host.releaseMotion = {
                    if (resumeCommand && host.gestures?.active != true && !avatar.active) {
                        camera?.let { position(it.copy(animate = true)) }
                    }
                    resumeCommand = false
                }
                host.gestures = RoadGestures(host, events, {
                    if (!placed || destroyed) null else road.cameraPosition.let {
                        RoadGestures.Pose(it.zoom, it.bearing, it.tilt)
                    }
                }) {
                    motion.cancel()
                    camera = null
                    avatar.gesture()
                }
            }
            road.addOnCameraMoveStartedListener { reason ->
                if (reason == MapLibreMap.OnCameraMoveStartedListener.REASON_API_GESTURE) {
                    motion.cancel()
                    if (phone) host.gestures?.begin() else {
                        camera = null
                        avatar.gesture()
                        events.gesture()
                    }
                }
            }
            road.addOnCameraMoveListener {
                host.gestures?.moving()
                placeOverlays()
            }
            road.addOnCameraIdleListener {
                host.gestures?.idle()
                placeOverlays()
            }
            camera?.let { position(it) }
            avatar.ready()
            loadStyle(road)
        }
    }

    // Only the phone receives these changes. Android Auto keeps the host's mode.
    fun appearance(dark: Boolean) {
        if (night == dark || destroyed) return
        night = dark
        map?.let { loadStyle(it) }
    }

    private fun loadStyle(road: MapLibreMap) {
        val revision = ++styleRevision
        headlights = null
        style = null
        val json = if (night) nightStyle(daylight) else daylight
        road.setStyle(Style.Builder().fromJson(json)) { loaded ->
            if (destroyed || revision != styleRevision) return@setStyle
            // Sources and images are local to a style. Restore the last route and
            // pins without changing the camera or requesting a new route.
            start = RouteLine("approach")
            rest = RouteLine("rest")
            pins = emptyList()
            images.clear()
            loaded.addSource(GeoJsonSource("pins", emptyFeatures()))
            loaded.addLayer(SymbolLayer("pins","pins").withProperties(
                iconImage(get("symbol")), iconAnchor(get("anchor")), iconAllowOverlap(true),
                iconIgnorePlacement(true), symbolSortKey(get("priority")),
                iconPitchAlignment("viewport"), iconRotationAlignment("viewport")))
            style = loaded
            if (night) headlights = FacadeGlow(loaded)
            latest?.let { paint(loaded, it) }
            placeOverlays()
        }
    }

    private fun emptyFeatures() = FeatureCollection.fromFeatures(emptyArray<Feature>())
    private fun RoadPoint.point() = Point.fromLngLat(lon,lat)

    private inner class RouteLine(val source: String) {
        private var previous = emptyList<RoadPoint>()
        fun update(style: Style, path: List<RoadPoint>) {
            if (path == previous) return
            previous = path
            val line = style.getSourceAs<GeoJsonSource>(source) ?: return
            if (path.size < 2) line.setGeoJson(emptyFeatures())
            else line.setGeoJson(LineString.fromLngLats(path.map { it.point() }))
        }
    }

    override fun render(frame: RoadFrame) {
        if (destroyed) return
        latest = frame
        avatar.accept(frame, projected = !phone)
        frame.camera?.let { next ->
            val tracking = driver?.point != null && driver?.point == camera?.target &&
                frame.pins.any { it.id == "car" && it.point == next.target }
            camera = next
            if (!avatar.active) position(next, tracking)
        }
        avatar.ready()
        if (avatar.active) motion.cancel()
        updateOverlays(frame)
        style?.let { paint(it,frame) }
    }

    /** Host template insets are in physical pixels on the projected display. */
    internal fun viewport(area: Rect, deferPosition: Boolean = false) {
        if (viewport == area) return
        viewport.set(area)
        avatar.viewport(area)
        if (!deferPosition && !avatar.active) camera?.let { position(it.copy(animate = true)) }
    }

    internal fun rotateOrbit(dx: Float, dy: Float): Boolean =
        !phone && !destroyed && latest?.focus == true &&
            avatar.rotate(dx, dy)

    /** A projected drag or pinch may start partway through a flight. */
    internal fun interrupt(current: RoadCamera): RoadCamera {
        if (!motion.running) return current
        motion.cancel()
        val actual = snapshot() ?: return current
        return current.copy(target = actual.point, zoom = actual.zoom, bearing = actual.bearing,
            tilt = actual.tilt, animate = false)
    }

    internal fun panTarget(dx: Float, dy: Float): RoadPoint? {
        val road = map ?: return null
        val centre = road.cameraPosition.target ?: return null
        val focus = road.projection.toScreenLocation(centre)
        focus.offset(dx, dy)
        val p = road.projection.fromScreenLocation(focus)
        return RoadPoint(p.latitude, p.longitude)
    }

    private fun snapshot(): MapAim? {
        if (!placed || destroyed || host.gestures?.active == true) return null
        val current = map?.cameraPosition ?: return null
        val p = current.target ?: return null
        val padding = current.padding
        return MapAim(RoadPoint(p.latitude, p.longitude), current.zoom + 1,
            current.bearing, current.tilt, padding?.getOrNull(1) ?: 0.0, padding?.getOrNull(3) ?: 0.0,
            padding?.getOrNull(0) ?: 0.0, padding?.getOrNull(2) ?: 0.0)
    }

    private fun move(aim: MapAim) {
        val road = map ?: return
        val position = CameraPosition.Builder()
            .target(LatLng(aim.point.lat, aim.point.lon))
            .zoom(aim.zoom - 1).bearing(aim.bearing).tilt(aim.tilt)
            .padding(aim.left, aim.top, aim.right, aim.bottom).build()
        road.moveCamera(CameraUpdateFactory.newCameraPosition(position))
        placeOverlays()
    }

    private fun position(command: RoadCamera, tracking: Boolean = false) {
        if (map == null || surface.height == 0 || surface.width == 0) return
        if (host.touching || host.gestures?.active == true) {
            resumeCommand = true
            return
        }
        // MapLibre uses a 512 px world at z0. Google uses 256 px.
        val bounds = Rect(0, 0, surface.width, surface.height)
        // During display rotation the previous host insets can be outside
        // the new surface until Android Auto sends the resized viewport.
        if (!viewport.isEmpty && !bounds.intersect(viewport)) {
            bounds.set(0, 0, surface.width, surface.height)
        }
        val lead = if (command.ahead) bounds.height() * .38 else 0.0
        val next = MapAim(command.target, command.zoom, command.bearing, command.tilt,
            bounds.top + lead, (surface.height - bounds.bottom).toDouble(),
            bounds.left.toDouble(), (surface.width - bounds.right).toDouble())
        motion.move(snapshot(), next, placed && command.animate, tracking)
        placed = true
    }

    private fun paint(style: Style, frame: RoadFrame) {
        val path = frame.route
        start.update(style, path.take(2))
        rest.update(style, if (path.size > 2) path.subList(1,path.size) else emptyList())
        val markers = frame.pins.filter { it.id != "car" && it.id != "light" }
        if (markers != pins) {
            pins = markers
            val data = pins.map { pin ->
                if (images.add(pin.icon)) style.addImage(pin.icon, icons.get(pin.icon))
                Feature.fromGeometry(pin.point.point()).apply {
                    addStringProperty("symbol", pin.icon)
                    addStringProperty("anchor", pin.anchor.alignment)
                    addNumberProperty("priority", pin.level)
                }
            }
            style.getSourceAs<GeoJsonSource>("pins")?.setGeoJson(FeatureCollection.fromFeatures(data))
        }
    }

    private fun updateOverlays(frame: RoadFrame) {
        light.update(frame.pins.firstOrNull { it.id == "light" })
        val vehicle = frame.pins.firstOrNull { it.id == "car" }
        if (vehicle != null && driver?.icon != vehicle.icon) {
            car.setImageBitmap(icons.get(vehicle.icon))
        }
        driver = vehicle
        car.visibility = if (vehicle == null || avatar.hasPixels) View.INVISIBLE else View.VISIBLE
        placeOverlays()
    }

    // Only successive driving fixes can use the interpolated follow position.
    // When returning from a pan or a preview, the camera can be kilometres
    // away from the vehicle. Keep both markers on their geographic points.
    private fun placeOverlays() {
        val road = map ?: return
        val lamp = light.pin
        val lampPoint = if (avatar.docked) null else lamp?.point?.let {
            road.projection.toScreenLocation(LatLng(it.lat, it.lon))
        }
        if (avatar.light(lamp, lampPoint)) light.view.visibility = View.INVISIBLE
        else lampPoint?.let(light::place)
        val pin = driver
        val current = road.cameraPosition
        headlights?.update(latest, pin, avatar.active && avatar.hasPixels && current.zoom >= 18)
        if (pin == null) return
        val point = if (motion.running && !motion.travelling && !avatar.active &&
            camera?.target == pin.point) current.target else null
        val pixel = road.projection.toScreenLocation(point ?: LatLng(pin.point.lat,pin.point.lon))
        avatar.place(pixel, current.bearing, current.tilt, night, current.zoom + 1.0)
        car.x = pixel.x - car.drawable.intrinsicWidth / 2f
        car.y = pixel.y - car.drawable.intrinsicHeight / 2f
        car.rotation = (pin.rotation - current.bearing).toFloat()
    }

    override fun start() = surface.onStart()
    override fun resume() {
        surface.onResume()
        avatar.resume()
        if (resumeCommand && !avatar.active) camera?.let { position(it.copy(animate = true)) }
        resumeCommand = false
        placeOverlays()
    }
    override fun pause() {
        host.gestures?.reset()
        resumeCommand = motion.running
        motion.cancel()
        avatar.pause()
        surface.onPause()
    }
    override fun stop() = surface.onStop()
    override fun lowMemory() = surface.onLowMemory()
    override fun destroy() {
        destroyed = true
        motion.cancel()
        host.interruptMotion = null
        host.releaseMotion = null
        host.readTiltPose = null
        host.previewTilt = null
        host.commitTilt = null
        host.gestures?.reset()
        host.gestures = null
        headlights = null
        avatar.dispose()
        map = null
        style = null
        surface.onDestroy()
        host.removeAllViews()
    }
}

// Keep road and label geometry identical in both modes. Recolour the actual
// vector style instead of dimming the vehicle pointer or the signal markers.
private fun nightStyle(json: String): String {
    val palette = mapOf(
        "#8797a8" to "#45576f", "#b0bdc9" to "#233247", "#f6f7fa" to "#8fa4bf",
        "#edf0f2" to "#172332", "#f6fbff" to "#9db4ce",
        "#c4e9ce" to "#183d36", "#e2eee7" to "#203635", "#c0e8ce" to "#1b4035",
        "#f6e8cb" to "#403933", "#f9dfe4" to "#422f40", "#f6eed6" to "#393336",
        "#9dd6f4" to "#0a344e", "#d6dfe5" to "#28374a", "#c6cfd5" to "#334657",
        "#cdd5db" to "#293747", "#aebfca" to "#2e4155", "#ffffff" to "#4d6176",
        "#ffde91" to "#9b7851", "#113f95" to "#0b3169", "#267bff" to "#439aff",
        "#33475b" to "#ecf4ff", "#405970" to "#bfd4ed"
    )
    return Regex("#[0-9a-f]{6}").replace(
        json.replace("\"text-halo-color\":\"#ffffff\"", "\"text-halo-color\":\"#132032\"")
    ) { palette[it.value] ?: it.value }
}
