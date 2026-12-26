package de.nabil.priocar

import android.animation.ValueAnimator
import android.content.Context
import android.os.SystemClock
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.RectF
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
import org.maplibre.android.style.expressions.Expression.eq
import org.maplibre.android.style.expressions.Expression.get
import org.maplibre.android.style.expressions.Expression.interpolate
import org.maplibre.android.style.expressions.Expression.linear
import org.maplibre.android.style.expressions.Expression.stop
import org.maplibre.android.style.expressions.Expression.zoom
import org.maplibre.android.style.layers.TransitionOptions
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.android.tile.TileOperation
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point

private val routeStrokes = listOf("route", "route-border", "next", "next-border")

/** Swap the two layers in place, keeping tiles, labels and camera untouched. */
internal fun Style.showBuildings3d(enabled: Boolean) {
    val raised = visibility(if (enabled) "visible" else "none")
    getLayer("buildings")?.setProperties(raised)
    // The pavement is opaque. A translucent copy of exactly the same
    // stroke keeps the route visible through roofs at every camera angle.
    for (name in routeStrokes) {
        getLayer(name)?.setProperties(raised)
    }
    getLayer(CityLandmarks.ID)?.setProperties(raised)
    getLayer("headlight-wash")?.setProperties(raised)
    getLayer("footprints")?.setProperties(visibility(if (enabled) "none" else "visible"))
}

// Immediate fallback for devices without the custom GL layer. A change
// to an unknown phase must never wait for GeoJSON symbol placement.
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
    private val host = RoadTouch(context, ::choose)
    private val atmosphere = WeatherAtmosphere()
    private val buildingLight = MapBuildingLight()

    private fun choose(x: Float, y: Float) {
        pointAt(x, y)?.let { events.choose(it.lat, it.lon) }
    }

    /** Use the point actually under the crosshair. The camera target can
     * differ from this point after insets, terrain or a globe transition. */
    internal fun pickCentre(): RoadPoint? {
        if (!phone || paused || destroyed || !placed || host.touching || motion.running ||
            host.width < 1 || host.height < 1 || style?.isFullyLoaded != true) return null
        map?.cancelTransitions()
        return pointAt(host.width * .5f, host.height * .5f)
    }

    private fun pointAt(x: Float, y: Float): RoadPoint? {
        val road = map ?: return null
        val point = road.projection.fromScreenLocation(undrape(PointF(x, y)))
        val current = road.cameraPosition
        val centre = current.target
        val ground = RoadPoint(point.latitude, point.longitude)
        val picked = if (centre != null && earth?.ready == true) {
            val level = GlobeProjection.level(current.zoom, host.height, host.resources.displayMetrics.density)
            GlobeProjection.pick(RoadPoint(centre.latitude, centre.longitude), current.bearing,
                level, host.width, host.height, x, y, ground) ?: return null
        } else ground
        if (picked.lat !in -90.0..90.0 || !picked.lon.isFinite()) return null
        return if (picked.lon in -180.0..180.0) picked else
            picked.copy(lon = ((picked.lon + 180.0) % 360.0 + 360.0) % 360.0 - 180.0)
    }

    override val view: View get() = host
    private val surface: MapView
    private val car = ImageView(context)
    private val icons = RoadIcons(context)
    private val light = RoadLight(context, icons)
    private val signal = SignalLayer(host, icons, ::placeOverlays)
    private var accessLayer: RoadAccessLayer? = null
    private var map: MapLibreMap? = null
    private var style: Style? = null
    private var flagFrames: FlagFrames? = null
    private var earth: EarthLayer? = null
    private var streetLabels: StreetLabelOcclusion? = null
    private var buildings3d = true
    private var satellite = false
    private var terrain = false
    private var traffic = false
    private var tomTom = false
    private var contours: TerrainContours? = null
    internal val relief: TerrainSurface
    internal val hasTerrainMesh: Boolean get() = relief.ready
    private fun undrape(p: PointF) = relief.original(p)
    private fun project(p: PointF) = relief.project(p)

    private val trafficUpdate = Runnable { refreshTraffic() }
    private fun refreshTraffic() {
        host.removeCallbacks(trafficUpdate)
        if (!traffic || paused || destroyed) return
        val current = style ?: return
        if (tomTom) TomTomFlow.refresh(current) else TrafficFlow.refresh(current, map ?: return, events)
        host.postDelayed(trafficUpdate, 30_000)
    }
    private var roofs: PhotoRoofs? = null
    private var headlights: FacadeGlow? = null
    private val heading = VehicleHeading()
    private var destroyed = false
    private var paused = true
    private var turning = false
    private val turnFrame = Runnable {
        turning = false
        if (!paused && !destroyed) placeOverlays()
    }
    private var placed = false
    private val motion = CameraMotion(host, ::move) { map?.triggerRepaint() }
    private var tourFrames: MapView.OnDidFinishRenderingFrameListener? = null
    private var resumeCommand = false
    private var camera: RoadCamera? = initialCamera
    private val viewport = Rect()
    private var latest: RoadFrame? = null
    private val streets = DisplayRoads()
    private val evidence = StreetEvidence(streets)
    internal fun streetEvidence(row: DoubleArray): Boolean? {
        val road = map ?: return null
        if (paused || destroyed || worldView || !host.isAttachedToWindow) return null
        return evidence.check(road, host.resources.displayMetrics.density, host.width, host.height, row)
    }
    private val streetFollow = StreetFollow()
    private var freeDrive: RoadFrame? = null
    private val retryStreet = Runnable {
        val raw = freeDrive
        if (!paused && !destroyed && raw != null && streets.deferred && !host.touching &&
            !motion.running && !avatar.active) {
            val snapshot = raw.copy(camera = null)
            val adjusted = streets.display(snapshot, map, host.resources.displayMetrics.density, host.width, host.height)
            if (!streets.deferred) freeDrive = null
            // No movement when tiles are absent. An idle camera must never
            // continually queue itself to retry a missing road.
            if (adjusted !== snapshot) display(streetFollow.apply(snapshot,adjusted,camera))
        }
    }

    private fun checkStreet() {
        if (streets.deferred && !destroyed && !paused) {
            host.removeCallbacks(retryStreet)
            host.postDelayed(retryStreet, 210)
        }
    }
    private var driver: RoadPin? = null
    private val phone = initialCamera == null
    private var frameStart = 0L
    private var lastZoom = 0.0
    private val frameBegin = MapView.OnWillStartRenderingFrameListener {
        frameStart = if (!paused && !destroyed) SystemClock.elapsedRealtimeNanos() else 0L
    }
    private val frameEnd = MapView.OnDidFinishRenderingFrameListener { _, _, _ ->
        val start = frameStart
        frameStart = 0L
        if (!paused && !destroyed && start != 0L) {
            ThermalProbe.frame(phone, SystemClock.elapsedRealtimeNanos() - start, lastZoom, night, satellite)
        }
    }
    private var worldView = false
    internal val vehicle = VehicleLayer(host)
    internal val avatar = RoadAvatar(host, events, ::snapshot, ::move, ::placeOverlays) { visible ->
        car.visibility = if (visible && driver != null && !worldView) View.VISIBLE else View.INVISIBLE
        // A stopped car can finish loading after the last camera callback.
        if (visible) headlights?.clear()
        else if (headlights != null && !turning && !paused && !destroyed) {
            turning = true
            host.postOnAnimation(turnFrame)
        }
    }
    private var pins = emptyList<RoadPin>()
    private var cameraLocations = emptyList<LatLng>()
    private var cameraSymbols: SymbolLayer? = null
    private var cameraDots: String? = null
    private var nextBounds = 0L
    private var nextVisibilityCheck = 0L
    private var liftScale = 1f
    // A paint translation moves every warning together without rebuilding
    // bitmaps, relaying out symbols or changing the route or GPS coordinates.
    private val cameraBob = CameraBob { lift ->
        cameraSymbols?.setProperties(iconTranslate(arrayOf(0f, -lift * liftScale)))
    }
    private val images = mutableSetOf<String>()
    private var start = RouteLine("approach")
    private var rest = RouteLine("rest")
    private var alternatives = emptyList<List<RoadPoint>>()
    private var choiceRevision = 0
    private var styleRevision = 0
    private val daylight by lazy {
        host.context.assets.open("road-style.json").bufferedReader().use {
            CityLandmarks.prepare(it.readText(), host.context.assets)
        }
    }
    private var ready = false

    init {
        MapLibre.getInstance(context.applicationContext)
        OfflineTiles.prepareMap(context.applicationContext)
        avatar.ground = vehicle
        surface = MapView(context, MapLibreMapOptions.createFromAttributes(context)
            .textureMode(true).compassEnabled(false).logoEnabled(false)
            .attributionEnabled(false).foregroundLoadColor(if (night) 0xff172332.toInt() else 0xffe6edf2.toInt())
            .camera(CameraPosition.Builder().target(initialCamera?.target?.let {
                LatLng(it.lat, it.lon)
            } ?: LatLng(53.54753,9.98738)).zoom(13.0).build()))
        relief = TerrainSurface(surface) {
            if (!destroyed && !paused && terrain) placeOverlays()
        }
        surface.addOnWillStartRenderingFrameListener(frameBegin)
        surface.addOnDidFinishRenderingFrameListener(frameEnd)
        host.addView(surface)
        host.addView(light.view, FrameLayout.LayoutParams(-2,-2))
        car.visibility = View.INVISIBLE
        host.addView(car, FrameLayout.LayoutParams(-2,-2))
        surface.addOnDidFailLoadingMapListener { if (!destroyed) events.failure() }
        surface.addOnTileActionListener { action, x, y, z, _, _, source ->
            if (source == TerrainStyle.SOURCE &&
                (action == TileOperation.EndParse || action == TileOperation.LoadFromCache)) {
                surface.post {
                    if (!destroyed && terrain) {
                        TerrainGrid.parsed(x, y, z)
                        map?.let { relief.update(it, latest?.performanceMode != false) }
                    }
                }
            }
            if (!ready && source == "streets" && action == TileOperation.EndParse) {
                surface.post {
                    if (!destroyed && !ready) {
                        ready = true
                        events.loaded()
                        checkStreet()
                        map?.let { publishBounds(it) }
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
                map?.let { publishBounds(it) }
                refreshCameraMotion()
                placeOverlays()
            }
        }
        surface.onCreate(null)
        surface.getMapAsync { road ->
            if (destroyed) return@getMapAsync
            map = road
            road.setMinZoomPreference(if (phone) 0.0 else 2.0)
            road.setMaxZoomPreference(23.5)
            road.setMaxPitchPreference(60.0)
            road.gesturesManager.standardGestureDetector.setIsLongpressEnabled(false)
            if (phone) {
                road.uiSettings.isTiltGesturesEnabled = false
                road.addOnMapClickListener { point ->
                    if (destroyed || style == null || alternatives.isEmpty()) false
                    else selectAlternative(road, undrape(road.projection.toScreenLocation(point)))
                }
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
                    streetFollow.detach()
                    avatar.gesture()
                }
            }
            road.addOnCameraMoveStartedListener { reason ->
                if (reason == MapLibreMap.OnCameraMoveStartedListener.REASON_API_GESTURE) {
                    motion.cancel()
                    if (phone) host.gestures?.begin() else {
                        camera = null
                        streetFollow.detach()
                        avatar.gesture()
                        events.gesture()
                    }
                }
            }
            road.addOnCameraMoveListener {
                host.gestures?.moving()
                if (phone) events.bearing(road.cameraPosition.bearing)
                placeOverlays()
                // Following GPS can keep the map moving without an idle event.
                if (events.watchBounds && !destroyed && !paused && SystemClock.uptimeMillis() >= nextBounds) {
                    publishBounds(road)
                }
                if (cameraLocations.isNotEmpty() && SystemClock.uptimeMillis() >= nextVisibilityCheck) {
                    refreshCameraMotion()
                }
            }
            road.addOnCameraIdleListener {
                host.gestures?.idle()
                if (phone && !destroyed) {
                    publishBounds(road)
                    events.bearing(road.cameraPosition.bearing)
                }
                refreshCameraMotion()
                refreshTraffic()
                checkStreet()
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
        buildingLight.clear()
        atmosphere.clear()
        flagFrames?.close()
        flagFrames = null
        cameraSymbols = null
        cameraDots = null
        accessLayer = null
        cameraBob.update(false)
        cameraLocations = emptyList()
        contours?.close()
        contours = null
        host.removeCallbacks(trafficUpdate)
        TrafficFlow.release(style)
        headlights?.dispose()
        headlights = null
        vehicle.remove()
        signal.remove()
        earth?.close()
        earth = null
        streetLabels = null
        style = null
        roofs?.close()
        roofs = null
        val base = if (night) nightStyle(daylight) else daylight
        val background = when {
            terrain -> TerrainStyle.apply(base, night)
            satellite -> SatelliteStyle.apply(base, night)
            else -> base
        }
        val json = when {
            !traffic -> background
            tomTom -> TomTomFlow.apply(background, night)
            else -> TrafficFlow.apply(background, night)
        }
        road.setStyle(Style.Builder().fromJson(if (night) NightLights.apply(json) else json)) { loaded ->
            if (destroyed || revision != styleRevision) return@setStyle
            // Sources and images are local to a style. Restore the last route and
            // pins without changing the camera or requesting a new route.
            start = RouteLine("approach")
            rest = RouteLine("rest")
            buildings3d = true // The asset starts with extrusions visible.
            flagFrames = CityLandmarks.install(loaded, surface, road, night)
            alternatives = emptyList()
            pins = emptyList()
            images.clear()
            loaded.addSource(GeoJsonSource("pins", emptyFeatures()))
            fun symbols(id: String, warnings: Boolean) = SymbolLayer(id, "pins")
                .withFilter(eq(get("warning"), warnings)).withProperties(
                    iconImage(get("symbol")), iconAnchor(get("anchor")), iconAllowOverlap(true),
                    iconIgnorePlacement(true), symbolSortKey(get("priority")),
                    iconPitchAlignment("viewport"), iconRotationAlignment("viewport"))
            if (events.watchBounds) {
                // Keep street and place names above both levels of detail.
                loaded.addSource(GeoJsonSource("camera-dots", emptyFeatures()))
                for (mobile in listOf(false, true)) {
                    val id = if (mobile) "mobile-dots" else "fixed-dots"
                    loaded.addLayerBelow(CircleLayer(id, "camera-dots")
                        .withFilter(eq(get("mobile"), mobile))
                        .withProperties(
                            circleRadius(interpolate(linear(), zoom(),
                                stop(2, if (mobile) 1.75f else .85f),
                                stop(10, if (mobile) 4.5f else 3.25f))),
                            circleColor(if (mobile) "#f1372b" else "#e52234"),
                            circleStrokeColor("#ffffff"),
                            circleStrokeWidth(interpolate(linear(), zoom(), stop(2, .15f), stop(10, 1f)))
                        ), "road-names")
                }
            }
            accessLayer = RoadAccessLayer(loaded, night)
            cameraSymbols = symbols("camera-pins", true).apply {
                setProperties(iconTranslateAnchor("viewport"))
                setIconTranslateTransition(TransitionOptions(0, 0))
                if (events.watchBounds) {
                    setProperties(iconSize(interpolate(linear(), zoom(), stop(10, .72f), stop(16, 1f))))
                }
                loaded.addLayerBelow(this, "road-names")
            }
            loaded.addLayer(symbols("pins", false))
            vehicle.install(loaded, road)
            signal.install(loaded, road)
            if (terrain) {
                contours = TerrainContours(road, loaded)
                relief.install(loaded)
            }
            // The globe obscures planar map layers at world zooms.
            if (phone) {
                earth = EarthLayer(surface, road, night, ::placeOverlays).also { it.install(loaded) }
            }
            style = loaded
            streetLabels = StreetLabelOcclusion(loaded, host.context.assets)
            refreshTraffic()
            if (night) headlights = FacadeGlow(loaded, if (flagFrames != null) host.context.assets else null)
            latest?.let { paint(loaded, it) } ?: refreshFlags()
            placeOverlays()
        }
    }

    private fun publishBounds(road: MapLibreMap) {
        if (!events.watchBounds || surface.width == 0 || surface.height == 0) return
        if (worldView) return
        nextBounds = SystemClock.uptimeMillis() + 550L
        val bounds = road.projection.visibleRegion.latLngBounds
        events.bounds(bounds.latitudeSouth, bounds.longitudeWest, bounds.latitudeNorth,
            bounds.longitudeEast, road.cameraPosition.zoom + 1)
    }

    private fun emptyFeatures() = FeatureCollection.fromFeatures(emptyArray<Feature>())
    private fun RoadPoint.point() = Point.fromLngLat(lon,lat)

    private fun updateAlternatives(style: Style, paths: List<List<RoadPoint>>) {
        if (alternatives == paths) return
        alternatives = paths
        val revision = ++choiceRevision
        val source = style.getSourceAs<GeoJsonSource>("alternatives")
            ?: GeoJsonSource("alternatives", emptyFeatures()).also {
                style.addSource(it)
                style.addLayerBelow(LineLayer("alternatives", "alternatives").withProperties(
                    lineColor(if (night) 0xff8296b1.toInt() else 0xff7a8eac.toInt()),
                    lineWidth(7f), lineCap("round"), lineJoin("round")), "pavement-route-border")
            }
        source.setGeoJson(FeatureCollection.fromFeatures(paths.mapIndexedNotNull { index, path ->
            if (path.size < 2) return@mapIndexedNotNull null
            Feature.fromGeometry(LineString.fromLngLats(path.map { it.point() })).apply {
                addNumberProperty("choice", index)
                addNumberProperty("revision", revision)
            }
        }))
    }

    // Let MapLibre confirm the single tap. Query the rendered strokes, including
    // the selected route's outline, so overlapping roads never select a hidden line.
    private fun selectAlternative(road: MapLibreMap, point: PointF): Boolean {
        for (dp in intArrayOf(0, 6, 14)) {
            val r = dp * host.resources.displayMetrics.density
            val hits = if (dp == 0) {
                road.queryRenderedFeatures(point, "pavement-route-border", "pavement-next-border", "alternatives")
            } else {
                val area = RectF(point.x - r, point.y - r, point.x + r, point.y + r)
                road.queryRenderedFeatures(area, "pavement-route-border", "pavement-next-border", "alternatives")
            }
            if (hits.isEmpty()) continue
            if (hits.any { !it.hasProperty("choice") }) return false
            // GeoJSON updates run asynchronously. Never interpret a previous
            // route's hit using the new list of choices.
            val hit = hits.firstOrNull { it.getNumberProperty("revision")?.toInt() == choiceRevision }
                ?: return false
            val index = hit.getNumberProperty("choice")?.toInt() ?: return false
            if (index !in alternatives.indices) return false
            events.alternative(index)
            return true
        }
        return false
    }

    private inner class RouteLine(val source: String) {
        private var previous = emptyList<RoadPoint>()
        private var previousTraffic: RouteTraffic? = null
        private var previousCount = 0
        fun update(style: Style, path: List<RoadPoint>, traffic: RouteTraffic?, count: Int = path.size) {
            if (previousTraffic === traffic && previousCount == count && path == previous) return
            previous = path
            previousTraffic = traffic
            previousCount = count
            val line = style.getSourceAs<GeoJsonSource>(source) ?: return
            if (path.size < 2) line.setGeoJson(emptyFeatures())
            else if (traffic != null) line.setGeoJson(traffic.features(path, count))
            else line.setGeoJson(LineString.fromLngLats(path.map { it.point() }))
        }
    }

    // Change the lens of an explored map without substituting a GPS fix.
    override fun orient(north: Boolean, tilt: Double?): Boolean {
        if (!phone || paused || destroyed || host.touching) return false
        host.gestures?.reset()
        map?.cancelTransitions()
        val from = snapshot() ?: return false
        if (!avatar.releaseCamera()) return false
        resumeCommand = false
        camera = null
        streetFollow.detach()
        motion.move(from, from.copy(bearing = if (north) 0.0 else from.bearing,
            tilt = tilt ?: from.tilt), true)
        return true
    }

    override fun render(frame: RoadFrame) {
        if (destroyed) return
        val positioned = streets.display(frame, map, host.resources.displayMetrics.density, host.width, host.height)
        freeDrive = if (streets.deferred) frame else null
        display(streetFollow.apply(frame,positioned,camera))
    }

    private fun display(frame: RoadFrame) {
        latest = frame
        if (satellite != frame.satellite || terrain != frame.terrain || traffic != frame.traffic ||
            (frame.traffic && tomTom != frame.tomTom)) {
            satellite = frame.satellite
            terrain = frame.terrain
            traffic = frame.traffic
            tomTom = frame.tomTom
            relief.enable(terrain)
            map?.let { loadStyle(it) }
        }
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
        val p = road.projection.fromScreenLocation(relief.panTarget(focus, dx, dy))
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
        if (paused && command.tourFlight != null) {
            resumeCommand = true
            return
        }
        if (map == null || surface.height == 0 || surface.width == 0) return
        if (host.touching || host.gestures?.active == true) {
            resumeCommand = true
            return
        }
        // MapLibre uses a 512 px world at z0. Our camera uses 256 px.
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
        val flight = command.tourFlight
        if (flight != null && tourFrames == null) {
            val listener = MapView.OnDidFinishRenderingFrameListener { _, _, _ -> motion.renderedFrame() }
            tourFrames = listener
            surface.addOnDidFinishRenderingFrameListener(listener)
        }
        val arrived: (() -> Unit)? = if (flight != null) {
            { if (!destroyed) events.tourArrived(flight) }
        } else null
        motion.move(snapshot(), next, placed && command.animate, tracking, arrived)
        placed = true
    }

    private fun paint(style: Style, frame: RoadFrame) {
        earth?.update(frame)
        if (frame.buildings3d != buildings3d) {
            buildings3d = frame.buildings3d
            style.showBuildings3d(buildings3d)
            map?.cameraPosition?.let { streetLabels?.update(buildings3d, it.tilt, it.target?.latitude ?: 0.0) }
        }
        refreshFlags()
        if (frame.satellite && buildings3d) {
            if (roofs == null) roofs = PhotoRoofs(style, night)
            map?.let { roofs?.update(it, frame) }
        } else if (roofs != null) {
            roofs?.close()
            roofs = null
        }
        map?.let { accessLayer?.update(frame.access, it.cameraPosition.zoom) }
        updateAlternatives(style, frame.alternatives)
        val path = frame.route
        start.update(style, path.take(2), frame.routeTraffic, path.size)
        rest.update(style, path.routeRest(), frame.routeTraffic)
        if (events.watchBounds && cameraDots != frame.cameraDots) {
            cameraDots = frame.cameraDots
            style.getSourceAs<GeoJsonSource>("camera-dots")?.apply {
                if (frame.cameraDots == null) setGeoJson(emptyFeatures())
                else setGeoJson(frame.cameraDots)
            }
        }
        val markers = frame.pins.filter { it.id != "car" && it.id != "light" }
        val pinsChanged = markers != pins
        if (pinsChanged) {
            pins = markers
            cameraLocations = pins.mapNotNull { if (it.isCamera) LatLng(it.point.lat, it.point.lon) else null }
            val data = pins.map { pin ->
                val count = if (events.watchBounds && (pin.icon == "camera" || pin.icon == "mobile")) pin.level else 0
                val name = if (count > 1) "${pin.icon}-$count" else pin.icon
                if (images.add(name)) {
                    style.addImage(name, if (count > 1) icons.cameraCount(pin.icon, count) else icons.get(pin.icon))
                }
                Feature.fromGeometry(pin.point.point()).apply {
                    addStringProperty("symbol", name)
                    addStringProperty("anchor", pin.anchor.alignment)
                    addBooleanProperty("warning", pin.isCamera)
                    val active = pin.icon == "active" || pin.icon == "activeMobile"
                    addNumberProperty("priority", if (active) 1000 else pin.level)
                }
            }
            style.getSourceAs<GeoJsonSource>("pins")?.setGeoJson(FeatureCollection.fromFeatures(data))
        }
        if (pinsChanged || detailedMotion != frame.performanceMode) refreshCameraMotion()
    }

    private fun refreshFlags() {
        flagFrames?.update(!paused && !destroyed && buildings3d, latest?.performanceMode != false &&
            ThermalProbe.full(phone, ThermalProbe.FLAGS))
    }

    private var detailedMotion = true
    private fun refreshCameraMotion() {
        nextVisibilityCheck = SystemClock.uptimeMillis() + 250L
        detailedMotion = latest?.performanceMode != false
        val road = map
        val visible = if (!destroyed && !paused && !worldView && road != null && cameraSymbols != null &&
            cameraLocations.isNotEmpty() && surface.width > 0 && surface.height > 0) {
            val bounds = road.projection.visibleRegion.latLngBounds
            cameraLocations.any { bounds.contains(it) }
        } else false
        cameraBob.update(visible, detailedMotion)
    }

    private fun updateOverlays(frame: RoadFrame) {
        light.update(frame.pins.firstOrNull { it.id == "light" })
        val vehicle = frame.pins.firstOrNull { it.id == "car" }
        if (vehicle != null && driver?.icon != vehicle.icon) {
            car.setImageBitmap(icons.get(vehicle.icon))
        }
        if (vehicle != null) {
            heading.turn(vehicle.rotation, SystemClock.uptimeMillis(), driver != null && avatar.selected &&
                !paused && host.isAttachedToWindow && ValueAnimator.areAnimatorsEnabled())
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
        roofs?.update(road, latest, ThermalProbe.full(phone, ThermalProbe.ROOFS))
        contours?.update(latest?.performanceMode != false)
        if (terrain) relief.update(road, latest?.performanceMode != false)
        // Screen-space overlays use a planar SDK projection. Don't float
        // the location arrow or the live signal in space beside the globe.
        val current = road.cameraPosition
        lastZoom = current.zoom
        val sky = if (!paused && !destroyed && current.zoom >= 13 && latest?.buildings3d == true)
            latest?.weather else null
        buildingLight.update(road, style, flagFrames, sky, night)
        accessLayer?.update(latest?.access.orEmpty(), current.zoom)
        if (phone && earth?.ready == true && current.zoom < 5.0 &&
            GlobeProjection.level(current.zoom, host.height, host.resources.displayMetrics.density) < 2.85) {
            if (!worldView) {
                worldView = true
                atmosphere.clear()
                // The globe is an opaque spherical layer. A planar bounding
                // box here would load hidden sites and give a false total.
                if (events.watchBounds) events.hideBounds()
                refreshCameraMotion()
            }
            car.visibility = View.INVISIBLE
            light.view.visibility = View.INVISIBLE
            signal.place(null)
            headlights?.clear()
            avatar.place(null, current.bearing, current.tilt, night, current.zoom + 1.0)
            return
        }
        if (worldView) {
            worldView = false
            publishBounds(road)
            refreshCameraMotion()
            car.visibility = if (driver == null || avatar.hasPixels) View.INVISIBLE else View.VISIBLE
        }
        if (!paused && !destroyed) atmosphere.update(surface, road, current, style, latest, night)
        val lamp = light.pin
        val lampPoint = if (avatar.docked) null else lamp?.point?.let {
            project(road.projection.toScreenLocation(LatLng(it.lat, it.lon)))
        }
        val docked = avatar.light(lamp, lampPoint)
        val anchored = signal.place(if (docked) null else lamp)
        if (docked || anchored || lampPoint == null) light.view.visibility = View.INVISIBLE
        else light.place(lampPoint)
        val pin = driver
        // MapLibre projects the translation through the pitched map even
        // for upright icons. Bound the compensation near the foreground.
        liftScale = (1.0 / kotlin.math.cos(Math.toRadians(current.tilt))).coerceAtMost(1.6).toFloat()
        streetLabels?.update(buildings3d, current.tilt, current.target?.latitude ?: 0.0)
        if (pin == null) {
            headlights?.clear()
            return
        }
        val point = if (motion.running && !motion.travelling && !avatar.active &&
            camera?.target == pin.point) current.target else null
        val pixel = project(road.projection.toScreenLocation(point ?: LatLng(pin.point.lat,pin.point.lon)))
        val now = SystemClock.uptimeMillis()
        val yaw = heading.at(now)
        if (heading.moving(now) && !turning && !paused && host.isAttachedToWindow) {
            turning = true
            host.postOnAnimation(turnFrame)
        }
        avatar.place(pixel, current.bearing, current.tilt, night, current.zoom + 1.0,
            heading = yaw, following = point != null, weather = atmosphere.weather)
        // The beam and model share the interpolated ground point and geographic
        // heading. Orbiting or panning the map must never steer the headlights.
        headlights?.let { glow ->
            if (paused || !avatar.hasPixels || current.zoom < 15.5 || current.tilt < 3 ||
                pixel.x !in 0f..host.width.toFloat() || pixel.y !in 0f..host.height.toFloat()) glow.clear()
            else glow.update(latest, pin.copy(rotation = yaw, point = point?.let {
                RoadPoint(it.latitude, it.longitude)
            } ?: pin.point), ThermalProbe.full(phone, ThermalProbe.GLOW))
        }
        car.x = pixel.x - car.drawable.intrinsicWidth / 2f
        car.y = pixel.y - car.drawable.intrinsicHeight / 2f
        car.rotation = (yaw - current.bearing).toFloat()
    }

    override fun start() = surface.onStart()
    override fun resume() {
        paused = false
        StreetEvidenceChannel.visible(this, true)
        surface.onResume()
        avatar.resume()
        refreshFlags()
        refreshCameraMotion()
        refreshTraffic()
        if (resumeCommand && !avatar.active) camera?.let { position(it.copy(animate = true)) }
        resumeCommand = false
        placeOverlays()
    }
    override fun pause() {
        paused = true
        buildingLight.clear()
        atmosphere.clear()
        StreetEvidenceChannel.visible(this, false)
        evidence.clear()
        frameStart = 0L
        refreshFlags()
        cameraBob.update(false)
        host.removeCallbacks(trafficUpdate)
        host.removeCallbacks(turnFrame)
        turning = false
        headlights?.clear()
        host.gestures?.reset()
        resumeCommand = motion.running || (resumeCommand && camera?.tourFlight != null)
        motion.cancel()
        avatar.pause()
        surface.onPause()
    }
    override fun stop() = surface.onStop()
    override fun lowMemory() = surface.onLowMemory()
    override fun destroy() {
        buildingLight.clear()
        atmosphere.clear()
        host.removeCallbacks(retryStreet)
        freeDrive = null
        destroyed = true
        StreetEvidenceChannel.visible(this, false)
        evidence.clear()
        surface.removeOnWillStartRenderingFrameListener(frameBegin)
        surface.removeOnDidFinishRenderingFrameListener(frameEnd)
        tourFrames?.let { surface.removeOnDidFinishRenderingFrameListener(it) }
        tourFrames = null
        flagFrames?.close()
        flagFrames = null
        cameraSymbols = null
        cameraBob.destroy()
        contours?.close()
        contours = null
        relief.enable(false)
        host.removeCallbacks(trafficUpdate)
        TrafficFlow.release(style)
        host.removeCallbacks(turnFrame)
        headlights?.dispose()
        roofs?.close()
        roofs = null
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
        vehicle.remove()
        signal.remove()
        earth?.close()
        earth = null
        streetLabels = null
        style = null
        surface.onDestroy()
        host.removeAllViews()
    }
}

// Keep road and label geometry identical in both modes. Recolour the actual
// vector style instead of dimming the vehicle pointer or the signal markers.
internal fun nightStyle(json: String): String {
    val palette = mapOf(
        "#8797a8" to "#45576f", "#b0bdc9" to "#233247", "#f6f7fa" to "#8fa4bf",
        "#edf0f2" to "#172332", "#f6fbff" to "#9db4ce",
        "#c4e9ce" to "#183d36", "#e2eee7" to "#203635", "#c0e8ce" to "#1b4035",
        "#f6e8cb" to "#403933", "#f9dfe4" to "#422f40", "#f6eed6" to "#393336",
        "#9dd6f4" to "#0a344e", "#d6dfe5" to "#28374a", "#c6cfd5" to "#334657",
        "#c7d4e4" to "#536b87",
        "#cdd5db" to "#293747", "#aebfca" to "#2e4155", "#ffffff" to "#4d6176", "#e7edf1" to "#4d6176",
        "#ffde91" to "#9b7851", "#113f95" to "#0b3169", "#267bff" to "#439aff",
        "#23ab70" to "#43cf94", "#f59516" to "#ffae42", "#ee4234" to "#ff6258",
        "#33475b" to "#ecf4ff", "#405970" to "#bfd4ed"
    )
    return Regex("#[0-9a-f]{6}").replace(
        json.replace("\"text-halo-color\":\"#ffffff\"", "\"text-halo-color\":\"#132032\"")
    ) { palette[it.value] ?: it.value }
}
