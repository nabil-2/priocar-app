package de.nabil.priocar

import android.content.Context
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

/** The key-free renderer uses perspective vector geometry and upright labels. */
class NativeRoad(context: Context, private val events: RoadEvents) : RoadSurface {
    private val host = RoadTouch(context) { x, y ->
        map?.projection?.fromScreenLocation(android.graphics.PointF(x, y))?.let {
            events.choose(it.latitude, it.longitude)
        }
    }
    override val view: View get() = host
    private val surface: MapView
    private val car = ImageView(context)
    private val icons = RoadIcons(context)
    private var map: MapLibreMap? = null
    private var style: Style? = null
    private var destroyed = false
    private var placed = false
    private var camera: RoadCamera? = null
    private var latest: RoadFrame? = null
    private var driver: RoadPin? = null
    private var pins = emptyList<RoadPin>()
    private val images = mutableSetOf<String>()
    private val start = RouteLine("approach")
    private val rest = RouteLine("rest")
    private var ready = false

    init {
        MapLibre.getInstance(context.applicationContext)
        surface = MapView(context, MapLibreMapOptions.createFromAttributes(context)
            .textureMode(true).compassEnabled(false).logoEnabled(false)
            .attributionEnabled(false).foregroundLoadColor(0xffe6edf2.toInt())
            .camera(CameraPosition.Builder().target(LatLng(53.54753,9.98738)).zoom(13.0).build()))
        host.addView(surface)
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
        surface.addOnLayoutChangeListener { _, _, top, _, bottom, _, oldTop, _, oldBottom ->
            if (!destroyed && bottom-top != oldBottom-oldTop) {
                camera?.let { position(it.copy(animate = false)) }
                placeCar()
            }
        }
        surface.onCreate(null)
        surface.getMapAsync { road ->
            if (destroyed) return@getMapAsync
            map = road
            road.setMinZoomPreference(2.0)
            road.gesturesManager.standardGestureDetector.setIsLongpressEnabled(false)
            road.addOnCameraMoveStartedListener { reason ->
                if (reason == MapLibreMap.OnCameraMoveStartedListener.REASON_API_GESTURE) {
                    camera = null
                    events.gesture()
                }
            }
            road.addOnCameraMoveListener { placeCar() }
            road.addOnCameraIdleListener { placeCar() }
            camera?.let { position(it) }
            val json = context.assets.open("road-style.json").bufferedReader().use { it.readText() }
            road.setStyle(Style.Builder().fromJson(json)) { loaded ->
                if (!destroyed) {
                    style = loaded
                    loaded.addSource(GeoJsonSource("pins", emptyFeatures()))
                    loaded.addLayer(SymbolLayer("pins","pins").withProperties(
                        iconImage(get("symbol")), iconAllowOverlap(true),
                        iconIgnorePlacement(true), symbolSortKey(get("priority")),
                        iconPitchAlignment("viewport"), iconRotationAlignment("viewport")))
                    latest?.let { paint(loaded, it) }
                }
            }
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
        frame.camera?.let {
            camera = it
            position(it)
        }
        style?.let { paint(it,frame) }
    }

    private fun position(command: RoadCamera) {
        val road = map ?: return
        if (surface.height == 0 || surface.width == 0) return
        // MapLibre uses a 512 px world at z0. Google uses 256 px.
        val next = CameraPosition.Builder()
            .target(LatLng(command.target.lat, command.target.lon))
            .zoom(command.zoom - 1).bearing(command.bearing).tilt(command.tilt)
            .padding(0.0, if (command.ahead) surface.height * .38 else 0.0, 0.0, 0.0)
            .build()
        val update = CameraUpdateFactory.newCameraPosition(next)
        if (placed && command.animate) road.easeCamera(update,410,false)
        else road.moveCamera(update)
        placed = true
    }

    private fun paint(style: Style, frame: RoadFrame) {
        val path = frame.route
        start.update(style, path.take(2))
        rest.update(style, if (path.size > 2) path.subList(1,path.size) else emptyList())
        val markers = frame.pins.filter { it.id != "car" }
        if (markers != pins) {
            pins = markers
            val data = pins.map { pin ->
                if (images.add(pin.icon)) style.addImage(pin.icon, icons.get(pin.icon))
                Feature.fromGeometry(pin.point.point()).apply {
                    addStringProperty("symbol", pin.icon)
                    addNumberProperty("priority", pin.level)
                }
            }
            style.getSourceAs<GeoJsonSource>("pins")?.setGeoJson(FeatureCollection.fromFeatures(data))
        }
        val vehicle = frame.pins.firstOrNull { it.id == "car" }
        if (vehicle != null && driver?.icon != vehicle.icon) {
            car.setImageBitmap(icons.get(vehicle.icon))
        }
        driver = vehicle
        car.visibility = if (vehicle == null) View.INVISIBLE else View.VISIBLE
        placeCar()
    }

    // A native overlay follows the animated camera without a GeoJSON reparse
    // on every display frame. In exploration mode use the real GPS projection.
    private fun placeCar() {
        val road = map ?: return
        val pin = driver ?: return
        val current = road.cameraPosition
        val point = if (camera?.target == pin.point) current.target else null
        val pixel = road.projection.toScreenLocation(point ?: LatLng(pin.point.lat,pin.point.lon))
        car.x = pixel.x - car.drawable.intrinsicWidth / 2f
        car.y = pixel.y - car.drawable.intrinsicHeight / 2f
        car.rotation = (pin.rotation - current.bearing).toFloat()
    }

    override fun start() = surface.onStart()
    override fun resume() = surface.onResume()
    override fun pause() = surface.onPause()
    override fun stop() = surface.onStop()
    override fun lowMemory() = surface.onLowMemory()
    override fun destroy() {
        destroyed = true
        map = null
        style = null
        surface.onDestroy()
        host.removeAllViews()
    }
}
