package de.nabil.priocar

import android.animation.ValueAnimator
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
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.log2
import kotlin.math.max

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

    private val onChange: () -> Unit = ::notifyMode
    private val watching: Boolean

    init {
        store.changed = onChange
        background.execute { store.restore() }
        cleanup.execute { store.sweep() }
        // Some head units exhaust the per-UID callback limit. Explicit mode
        // queries and downloads can still work without automatic refresh.
        watching = runCatching { store.connectivity.registerDefaultNetworkCallback(watcher) }.isSuccess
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
                        "probe" -> NetworkProbe.sample(app, args["enabled"] == true, store.mode()["preferOffline"] == true)
                        else -> store.change(action,args)
                    }
                    ui.post {
                        if (!closed) {
                            if (action in listOf("delete","cancel","settings","removeCorridor")) cleanup.execute { store.sweep() }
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
        if (store.changed === onChange) store.changed = null
        if (watching) runCatching { store.connectivity.unregisterNetworkCallback(watcher) }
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
    private var flight: MapLibreMap.CancelableCallback? = null
    private var moving = false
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
                    move(position(call.arguments as Map<*,*>))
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
            road.addOnCameraIdleListener {
                moving = false
                bounds()
            }
            road.addOnCameraMoveStartedListener {
                moving = true
                if (!closed) channel.invokeMethod("moving",null)
            }
            pending?.let { move(it) }
            val style = context.assets.open("road-style.json").bufferedReader().use { it.readText() }
            road.setStyle(Style.Builder().fromJson(style)) { loaded ->
                // This is the flat area selector. Navigation over downloaded
                // tiles uses the regular NativeRoad and the driver's preference.
                loaded.showBuildings3d(false)
                bounds()
            }
            bounds()
        }
        owner.lifecycle.addObserver(this)
    }

    private fun move(next: CameraPosition) {
        pending = next
        val road = map ?: return
        if (!resumed) return
        val update = CameraUpdateFactory.newCameraPosition(next)
        // A superseded flight can finish after the next search has started.
        // Only the most recent, settled rectangle may enable a download.
        val callback = object : MapLibreMap.CancelableCallback {
            override fun onFinish() {
                if (flight !== this) return
                flight = null
                pending = null
                bounds()
            }
            override fun onCancel() = onFinish()
        }
        flight = callback
        val size = max(view.width, view.height)
        if (size == 0 || !ValueAnimator.areAnimatorsEnabled()) {
            road.moveCamera(update, callback)
            return
        }
        // MapLibre's native flight pulls back for distant places, and lets
        // a pan or pinch take over without waiting for the animation.
        val to = road.projection.toScreenLocation(checkNotNull(next.target))
        val spans = hypot(to.x - view.width * .5, to.y - view.height * .5) / size
        val steps = max(abs(next.zoom - road.cameraPosition.zoom), log2(1.0 + spans))
        val duration = (300 + 110 * steps).toInt().coerceIn(300, 1500)
        road.animateCamera(update, duration, callback)
    }

    private fun bounds() {
        val road = map ?: return
        if (closed || !resumed || moving || pending != null ||
            view.width == 0 || view.height == 0) return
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
        if (!resumed && !closed) {
            view.onResume()
            resumed = true
            pending?.let { move(it) } ?: bounds()
        }
    }
    override fun onPause(owner: LifecycleOwner) {
        if (resumed) {
            resumed = false
            flight = null
            moving = false
            map?.cancelTransitions()
            view.onPause()
        }
    }
    override fun onStop(owner: LifecycleOwner) {
        if (started) { view.onStop(); started = false }
    }
    override fun onDestroy(owner: LifecycleOwner) = dispose()
    override fun dispose() {
        if (closed) return
        closed = true
        owner.lifecycle.removeObserver(this)
        channel.setMethodCallHandler(null)
        onPause(owner)
        onStop(owner)
        map = null
        view.onDestroy()
    }
}
