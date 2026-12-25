package de.nabil.priocar

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.FrameLayout
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.Marker
import java.util.concurrent.Future
import com.google.android.libraries.navigation.NavigationApi
import com.google.android.libraries.navigation.NavigationView
import com.google.android.libraries.navigation.Navigator
import com.google.android.libraries.navigation.RoutingOptions
import com.google.android.libraries.navigation.Waypoint
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class GuidanceFactory(
    private val owner: MainActivity,
    private val access: NavigationAccess,
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        GuidanceView(owner, access, MethodChannel(messenger, "priocar/guide/$viewId"))
}

/** Snapshot the requested preferences before the asynchronous navigator callback.
 * DEFAULT_BEST is Google's traffic-sensitive ranking. The SDK has no separate
 * fastest-only or traffic switch. An omitted setting preserves the SDK default,
 * including avoidFerries=true in 7.6.1. An explicit false must override it. */
internal fun googleRoutingOptions(args: Map<*, *>): RoutingOptions? {
    val strategy = when (args["routeMode"]) {
        null, "fastest" -> RoutingOptions.RoutingStrategy.DEFAULT_BEST
        "shortest" -> RoutingOptions.RoutingStrategy.SHORTER
        else -> return null
    }
    val options = RoutingOptions()
        .travelMode(RoutingOptions.TravelMode.DRIVING)
        .routingStrategy(strategy)
    if ("avoidTolls" in args) options.avoidTolls(args["avoidTolls"] as? Boolean ?: return null)
    if ("avoidHighways" in args) options.avoidHighways(args["avoidHighways"] as? Boolean ?: return null)
    if ("avoidFerries" in args) options.avoidFerries(args["avoidFerries"] as? Boolean ?: return null)
    return options
}

/** One destination, one route request. Flutter rebuilds and location updates
 * only refresh PrioCar markers. Google owns guidance, speech and rerouting. */
internal class GuidanceView(
    private val owner: MainActivity,
    private val access: NavigationAccess,
    private val channel: MethodChannel
) : PlatformView, DefaultLifecycleObserver {
    private val host = FrameLayout(owner)
    private val main = Handler(Looper.getMainLooper())
    private var screen: NavigationView? = null
    private var navigator: Navigator? = null
    private var request: Future<Navigator.RouteStatus>? = null
    private var map: GoogleMap? = null
    private var requested = false
    private var layers = GoogleLayers(false, false, false, true)
    private var guiding = false
    private var disposed = false
    private var terminal = false
    private var started = false
    private var resumed = false
    private val icons = GooglePinIcons(owner) { map }
    private var performanceMode = true
    private val markers = mutableMapOf<String, Pair<RoadPin, Marker>>()
    private var pins = emptyList<RoadPin>()
    private val changed = Navigator.RouteChangedListener {
        main.post { if (guiding && !terminal) sendPath() }
    }
    private val rerouting = Navigator.ReroutingListener {
        main.post { if (guiding && !terminal) channel.invokeMethod("path", null) }
    }
    private val arrival = Navigator.ArrivalListener { event ->
        if (event.isFinalDestination) main.post { finish("arrived") }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val args = call.arguments as? Map<*, *>
                    val lat = (args?.get("lat") as? Number)?.toDouble()
                    val lon = (args?.get("lon") as? Number)?.toDouble()
                    if (disposed || requested || terminal || !access.enabled || args == null ||
                        lat == null || lat !in -90.0..90.0 || lon == null || lon !in -180.0..180.0) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val options = googleRoutingOptions(args)
                    result.success(options != null)
                    if (options != null) {
                        requested = true
                        performanceMode = args["performanceMode"] != false
                        val title = (args["title"] as? String).orEmpty().take(128)
                        layers = GoogleLayers(args["satellite"] == true, args["terrain"] == true,
                            args["traffic"] == true, args["buildings3d"] != false)
                        safely { start(lat, lon, title, options) }
                    }
                }
                "layers" -> {
                    val args = call.arguments as? Map<*, *>
                    if (requested && !disposed && !terminal && args != null) {
                        val previous = layers
                        // getMapAsync may still be pending. Remember only the
                        // newest visual settings, preserving the traffic switch.
                        layers = previous.copy(satellite = args["satellite"] == true,
                            terrain = args["terrain"] == true, buildings = args["buildings3d"] != false)
                        try {
                            map?.let { layers.applyTo(it, previous) }
                        } catch (_: RuntimeException) {
                            // A rejected layer must never terminate guidance.
                            layers = previous
                        }
                    }
                    result.success(null)
                }
                "traffic" -> {
                    val enabled = call.arguments as? Boolean
                    if (!disposed && !terminal && enabled != null) {
                        layers = layers.copy(traffic = enabled)
                        map?.isTrafficEnabled = enabled
                    }
                    result.success(null)
                }
                "pins" -> {
                    if (!disposed && !terminal) safely {
                        pins = (call.arguments as List<*>).mapNotNull { item ->
                            val row = item as List<*>
                            val id = row[0] as String
                            if (id == "car" || id == "goal") null
                            else RoadPin(id, RoadPoint(row[1] as Double, row[2] as Double),
                                row[3] as String, row[4] as Int, 0.0)
                        }
                        updateMarkers()
                    }
                    result.success(null)
                }
                "stop" -> {
                    finish("closed")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun start(lat: Double, lon: Double, title: String, options: RoutingOptions) {
        val navView = NavigationView(owner)
        owner.guidance = this
        screen = navView
        host.addView(navView)
        navView.onCreate(null)
        owner.lifecycle.addObserver(this)
        navView.getMapAsync { ready -> safely {
            map = ready
            layers.applyTo(ready)
            updateMarkers()
            if (guiding) follow(ready)
        } }
        navView.addOnNavigationUiChangedListener { visible ->
            if (guiding && !visible) main.post { finish("closed") }
        }
        main.postDelayed({ if (!guiding) finish("timeout") }, 90_000L)
        val requestId = NavigationAccess.nextNavigatorRequest()
        NavigationApi.getNavigator(owner, object : NavigationApi.NavigatorListener {
            override fun onNavigatorReady(ready: Navigator) {
                if (terminal || disposed) {
                    NavigationAccess.releaseIfLatest(requestId, ready)
                    return
                }
                navigator = ready
                safely {
                    ready.setTaskRemovedBehavior(Navigator.TaskRemovedBehavior.QUIT_SERVICE)
                    ready.addArrivalListener(arrival)
                    ready.addRouteChangedListener(changed)
                    ready.addReroutingListener(rerouting)
                    val waypoint = Waypoint.builder().setLatLng(lat, lon).setTitle(title).build()
                    val route = ready.setDestination(waypoint, options)
                    request = route
                    route.setOnResultListener { status ->
                        main.post { safely { handleRoute(status) } }
                    }
                }
            }
            override fun onError(errorCode: Int) = finish(NavigationAccess.failure(errorCode))
        })
    }

    private fun follow(ready: GoogleMap) {
        // A one-time grant may have expired while Google was loading the map.
        if (owner.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) !=
            PackageManager.PERMISSION_GRANTED) {
            finish("permission")
            return
        }
        try {
            ready.followMyLocation(GoogleMap.CameraPerspective.TILTED)
        } catch (_: SecurityException) {
            finish("permission")
        }
    }

    private fun handleRoute(status: Navigator.RouteStatus) {
        when (status) {
            Navigator.RouteStatus.OK -> {
                val nav = navigator ?: return
                nav.setAudioGuidance(Navigator.AudioGuidance.VOICE_ALERTS_AND_GUIDANCE)
                nav.startGuidance()
                screen?.apply {
                    setNavigationUiEnabled(true)
                    setHeaderEnabled(true)
                    setEtaCardEnabled(true)
                    setRecenterButtonEnabled(true)
                }
                guiding = true
                map?.let { follow(it) }
                if (terminal) return
                // Sample once after the accepted route. Do not start a
                // second route request or write Google's estimate to disk.
                val seconds = runCatching { nav.currentTimeAndDistance?.seconds }.getOrNull()
                channel.invokeMethod("guiding", seconds)
                sendPath()
            }
            Navigator.RouteStatus.NETWORK_ERROR -> finish("network")
            Navigator.RouteStatus.QUOTA_CHECK_FAILED -> finish("quota")
            Navigator.RouteStatus.LOCATION_DISABLED, Navigator.RouteStatus.LOCATION_UNKNOWN -> finish("location")
            Navigator.RouteStatus.ROUTE_CANCELED -> finish("closed")
            else -> finish("route")
        }
    }

    // Keep signal and camera matching on the actual turn, even after an
    // automatic reroute. Never send this path to an external route service.
    private fun sendPath() {
        val path = runCatching {
            val points = navigator?.currentRouteSegment?.latLngs ?: return@runCatching null
            DoubleArray(points.size * 2) { i ->
                if (i % 2 == 0) points[i / 2].latitude else points[i / 2].longitude
            }
        }.getOrNull()
        channel.invokeMethod("path", path)
    }

    private fun updateMarkers() {
        val ready = map ?: return
        val ids = pins.mapTo(mutableSetOf()) { it.id }
        val iter = markers.iterator()
        while (iter.hasNext()) {
            val m = iter.next()
            if (m.key !in ids) {
                icons.forget(m.key)
                m.value.second.remove()
                iter.remove()
            }
        }
        for (pin in pins) {
            val previous = markers[pin.id]
            if (previous?.first == pin) continue
            if (previous != null) {
                icons.forget(pin.id)
                previous.second.remove()
                markers.remove(pin.id)
            }
            val m = icons.add(ready, pin) ?: continue
            markers[pin.id] = pin to m
        }
        icons.update(performanceMode)
    }

    private inline fun safely(block: () -> Unit) {
        if (disposed || terminal) return
        try {
            block()
        } catch (_: SecurityException) {
            finish("permission")
        } catch (_: RuntimeException) {
            finish("unavailable")
        } catch (_: LinkageError) {
            finish("unavailable")
        }
    }

    private fun finish(reason: String) {
        if (terminal) return
        terminal = true
        guiding = false
        icons.destroy()
        main.removeCallbacksAndMessages(null)
        runCatching { request?.cancel(true) }
        request = null
        navigator?.let { n ->
            runCatching { n.removeArrivalListener(arrival) }
            runCatching { n.removeRouteChangedListener(changed) }
            runCatching { n.removeReroutingListener(rerouting) }
            runCatching { n.stopGuidance() }
            runCatching { n.clearDestinations() }
            runCatching { n.cleanup() }
        }
        navigator = null
        if (!disposed) channel.invokeMethod("ended", reason)
    }

    fun configuration(config: Configuration) = safely { screen?.onConfigurationChanged(config) }
    fun trim(level: Int) = safely { icons.trim(); screen?.onTrimMemory(level) }
    fun save(state: Bundle) = safely {
        // Never recreate a billable destination request on process restore.
        val ui = Bundle()
        screen?.onSaveInstanceState(ui)
        state.putBundle("priocar.guide.ui", ui)
    }

    override fun getView(): View = host
    override fun onStart(owner: LifecycleOwner) = safely {
        if (!started) { screen?.onStart(); started = true }
    }
    override fun onResume(owner: LifecycleOwner) = safely {
        if (!resumed) { screen?.onResume(); resumed = true; icons.resume() }
    }
    override fun onPause(owner: LifecycleOwner) {
        if (resumed) { icons.pause(); runCatching { screen?.onPause() }; resumed = false }
    }
    override fun onStop(owner: LifecycleOwner) {
        if (started) { runCatching { screen?.onStop() }; started = false }
    }
    override fun onDestroy(owner: LifecycleOwner) = dispose()
    override fun dispose() {
        if (disposed) return
        disposed = true
        if (owner.guidance === this) owner.guidance = null
        finish("closed")
        channel.setMethodCallHandler(null)
        owner.lifecycle.removeObserver(this)
        onPause(owner)
        onStop(owner)
        runCatching { screen?.onDestroy() }
        markers.clear()
        map = null
        screen = null
        host.removeAllViews()
    }
}
