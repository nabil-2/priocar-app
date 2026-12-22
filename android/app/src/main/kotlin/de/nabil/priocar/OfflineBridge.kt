package de.nabil.priocar

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import java.util.concurrent.Executors

internal class OfflineBridge(app: Context, messenger: BinaryMessenger) {
    private val store = OfflineStore.get(app)
    private val ui = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "priocar/offline")
    private val background = Executors.newSingleThreadExecutor()
    private val planner = Executors.newSingleThreadExecutor()
    private val reader = Executors.newSingleThreadExecutor()
    private val cleanup = Executors.newSingleThreadExecutor()
    private var listening = false
    private var closed = false

    private fun notifyMode() {
        ui.post { if (!closed && listening) channel.invokeMethod("modeChanged",store.mode()) }
    }

    private val watcher = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = notifyMode()
        override fun onLost(network: Network) = notifyMode()
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = notifyMode()
    }

    init {
        store.changed = ::notifyMode
        background.execute { store.restore() }
        cleanup.execute { store.sweep() }
        store.connectivity.registerDefaultNetworkCallback(watcher)
        channel.setMethodCallHandler { call,result ->
            val args = call.arguments as? Map<*,*> ?: emptyMap<String,Any>()
            val action = call.method
            if (action == "mode") {
                listening = true
                result.success(store.mode())
                return@setMethodCallHandler
            }
            val executor = when (action) {
                "route", "search" -> reader
                "estimate", "download" -> planner
                else -> background
            }
            executor.execute {
                try {
                    val response = when (action) {
                        "search" -> store.search(args)
                        "route" -> store.route(args)
                        "estimate" -> store.estimate(args)
                        "status" -> store.status()
                        else -> store.change(action,args)
                    }
                    ui.post {
                        if (!closed) {
                            if (action in listOf("delete","cancel","settings")) cleanup.execute { store.sweep() }
                            result.success(response)
                        }
                    }
                } catch (e: Exception) {
                    val message = if (e is IllegalArgumentException) e.message
                        else "Offlinekarten nicht verfügbar. Speicher und Verbindung prüfen."
                    ui.post { if (!closed) result.error("offline",message,null) }
                }
            }
        }
    }

    fun close() {
        closed = true
        store.changed = null
        store.connectivity.unregisterNetworkCallback(watcher)
        channel.setMethodCallHandler(null)
        background.shutdown()
        planner.shutdownNow()
        reader.shutdown()
        cleanup.shutdown()
    }
}

internal class OfflineMapFactory(private val owner: LifecycleOwner, private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        OfflinePicker(context, owner, MethodChannel(messenger,"priocar/offline-map/$viewId"),args as Map<*,*>)
}

/** The saved rectangle is the visible, unrotated map, including its edges. */
private class OfflinePicker(context: Context, private val owner: LifecycleOwner, private val channel: MethodChannel,
                            args: Map<*,*>) : PlatformView, DefaultLifecycleObserver {
    private val view: MapView
    private var map: MapLibreMap? = null
    private var closed = false
    private var pending: CameraPosition? = null
    private var started = false
    private var resumed = false

    private fun position(p: Map<*,*>) = CameraPosition.Builder()
        .target(LatLng(p.number("lat").coerceIn(-85.0,85.0),p.number("lon").coerceIn(-180.0,180.0)))
        .zoom(p.number("zoom").coerceIn(0.0,18.0)).build()

    init {
        MapLibre.getInstance(context.applicationContext)
        OfflineTiles.prepareMap(context.applicationContext)
        view = MapView(context,MapLibreMapOptions.createFromAttributes(context)
            .textureMode(true).logoEnabled(false).attributionEnabled(false).compassEnabled(false)
            .camera(position(args)))
        view.onCreate(null)
        channel.setMethodCallHandler { call,result ->
            when (call.method) {
                "bounds" -> { bounds(); result.success(null) }
                "move" -> {
                    val next = position(call.arguments as Map<*,*>)
                    if (map == null) pending = next
                    else map?.moveCamera(CameraUpdateFactory.newCameraPosition(next))
                    view.post { bounds() }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        view.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> view.post { bounds() } }
        view.getMapAsync { road ->
            if (closed) return@getMapAsync
            map = road
            road.setMinZoomPreference(0.0)
            road.uiSettings.isRotateGesturesEnabled = false
            road.uiSettings.isTiltGesturesEnabled = false
            road.addOnCameraIdleListener { bounds() }
            road.addOnCameraMoveStartedListener { if (!closed) channel.invokeMethod("moving",null) }
            pending?.let { road.moveCamera(CameraUpdateFactory.newCameraPosition(it)) }
            val style = context.assets.open("road-style.json").bufferedReader().use { it.readText() }
            road.setStyle(Style.Builder().fromJson(style)) { bounds() }
            bounds()
        }
        owner.lifecycle.addObserver(this)
    }

    private fun bounds() {
        val road = map ?: return
        if (closed || view.width == 0 || view.height == 0) return
        val region = road.projection.visibleRegion.latLngBounds
        val camera = road.cameraPosition
        val center = camera.target ?: return
        channel.invokeMethod("onBounds", mapOf("west" to region.longitudeWest,
            "east" to region.longitudeEast,"north" to region.latitudeNorth, "south" to region.latitudeSouth,
            "lat" to center.latitude, "lon" to center.longitude, "zoom" to camera.zoom))
    }

    override fun getView() = view
    override fun onStart(owner: LifecycleOwner) {
        if (!started && !closed) { view.onStart(); started = true }
    }
    override fun onResume(owner: LifecycleOwner) {
        if (!resumed && !closed) { view.onResume(); resumed = true }
    }
    override fun onPause(owner: LifecycleOwner) {
        if (resumed) { view.onPause(); resumed = false }
    }
    override fun onStop(owner: LifecycleOwner) {
        if (started) { view.onStop(); started = false }
    }
    override fun onDestroy(owner: LifecycleOwner) = dispose()
    override fun dispose() {
        if (closed) return
        closed = true
        map = null
        owner.lifecycle.removeObserver(this)
        channel.setMethodCallHandler(null)
        onPause(owner)
        onStop(owner)
        view.onDestroy()
    }
}
