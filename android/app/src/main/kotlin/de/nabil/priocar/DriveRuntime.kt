package de.nabil.priocar

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** One engine owns the GPS stream, downloads and route whether the phone or the car connects first.
 * Only an authorized car session may subscribe. No activity is launched on car connection. */
internal class DriveRuntime private constructor(private val app: Context) {
    companion object {
        private var current: DriveRuntime? = null
        fun get(context: Context): DriveRuntime =
            current ?: DriveRuntime(context.applicationContext).also { current = it }
    }

    val engine = FlutterEngine(app)
    private val messenger = engine.dartExecutor.binaryMessenger
    private val device = Device(app, messenger)
    private val main = Handler(Looper.getMainLooper())
    private val phone = MethodChannel(messenger, "priocar/phone")
    private val car = MethodChannel(messenger, "priocar/projection")
    private var finishing: Any? = null
    private var phoneReady = false
    private var carReady = false
    private var listener: CarDrive? = null
    private var cluster: ClusterSession? = null
    val connected get() = listener != null || cluster != null

    // A cached engine's registry outlives any one activity. Keep a single factory per
    // view type, and bind its delegate only for the lifetime of the current activity.
    private class Factory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        var delegate: PlatformViewFactory? = null
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
            checkNotNull(delegate).create(context, viewId, args)
    }

    private val offline = OfflineBridge(app, messenger)
    private val learning = LearningBridge(app, messenger)
    private val trips = TripBridge(app, messenger)
    // The projected map may ask for credential status before a phone activity exists.
    private val trafficKeys = TrafficKey.attach(app, messenger)
    private val fuelPrices = FuelPrices.attach(app, messenger)
    private val fuelMap = Factory()
    private val picker = Factory()
    private val road = Factory()
    init {
        val registry = engine.platformViewsController.registry
        registry.registerViewFactory("priocar/road", road)
        registry.registerViewFactory("priocar/offline-map", picker)
        registry.registerViewFactory("priocar/fuel-map", fuelMap)
        phone.setMethodCallHandler { call, result ->
            if (call.method == "ready") {
                phoneReady = true
                result.success(device.phone != null)
            } else result.notImplemented()
        }
        car.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    carReady = true
                    result.success(connected)
                }
                "frame" -> {
                    val data = call.arguments as? Map<*, *>
                    if (data != null) {
                        listener?.sample(data)
                        cluster?.sample(data)
                    }
                    result.success(null)
                }
                "shortRange", "confirmStation" -> {
                    // Only the centre screen can authorize a search or commit a stop.
                    val confirm = call.method == "confirmStation"
                    val owner = listener
                    val data = call.arguments as? Map<*, *>
                    if (owner == null || data == null || !carReady) {
                        result.success(if (confirm) false else null)
                    } else owner.rangeChoice(confirm, data, result::success)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun bindPhone(activity: MainActivity) {
        device.phone = activity
        picker.delegate = OfflineMapFactory(activity, messenger)
        fuelMap.delegate = FuelMapFactory(activity, messenger)
        road.delegate = RoadFactory(activity, messenger)
        if (phoneReady) phone.invokeMethod("visible", true)
    }

    fun unbindPhone(activity: MainActivity) {
        if (device.phone !== activity) return
        if (phoneReady) phone.invokeMethod("visible", false)
        device.vehicle.foreground(activity, false)
        device.phone = null
        road.delegate = null
        picker.delegate = null
        fuelMap.delegate = null
        releaseIfIdle()
    }

    fun screen(activity: MainActivity, visible: Boolean) {
        if (device.phone === activity) device.vehicle.foreground(activity, visible)
    }

    fun inPicture(activity: MainActivity) {
        if (device.phone === activity) device.inPicture()
    }

    fun attach(owner: CarDrive) {
        val previous = listener
        listener = owner
        // During rapid reconnect the old session may outlive the new one.
        // Retire its voice and expiry callbacks before publishing new turns.
        if (previous != null && previous !== owner) {
            if (carReady) car.invokeMethod("cancelRequest", null)
            previous.close()
        }
        connect()
    }

    fun attach(owner: ClusterSession) {
        // A replaced session can outlive the new one. Retire its display
        // before the new callback is bound, not on its eventual onDestroy.
        if (cluster !== owner) cluster?.close()
        cluster = owner
        connect()
    }

    private fun connect() {
        finishing = null
        device.vehicle.project(true)
        ProjectionLocation.enable(app)
        if (!engine.dartExecutor.isExecutingDart) {
            engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        } else if (carReady) car.invokeMethod("attach", null)
    }

    fun detach(owner: CarDrive) {
        if (listener !== owner) return
        listener = null
        // A live cluster keeps the projection attached, but it cannot approve
        // a pending route change initiated by the former centre session.
        if (cluster != null && carReady) car.invokeMethod("cancelRequest", null)
        disconnectIfIdle()
    }

    fun detach(owner: ClusterSession) {
        if (cluster !== owner) return
        cluster = null
        disconnectIfIdle()
    }

    private fun disconnectIfIdle() {
        if (connected) return
        device.vehicle.project(false)
        if (carReady) {
            val token = Any()
            finishing = token
            fun done() {
                if (finishing !== token) return
                finishing = null
                releaseIfIdle()
            }
            main.postDelayed({ done() }, 2000L)
            car.invokeMethod("detach", null, object : MethodChannel.Result {
                override fun success(result: Any?) = done()
                override fun error(code: String, message: String?, details: Any?) = done()
                override fun notImplemented() = done()
            })
        }
        ProjectionLocation.disable(app)
        releaseIfIdle()
    }

    fun request(owner: CarDrive, method: String, data: Any? = null, reply: (Any?) -> Unit = {}) {
        if (owner !== listener || !carReady) {
            reply("PrioCar startet …")
            return
        }
        car.invokeMethod(method, data, object : MethodChannel.Result {
            override fun success(result: Any?) { if (owner === listener) reply(result) }
            override fun error(code: String, message: String?, details: Any?) = success("Anfrage fehlgeschlagen")
            override fun notImplemented() = success("Nicht verfügbar")
        })
    }

    private fun releaseIfIdle() {
        // FlutterActivity still needs to detach plugins before engine teardown.
        main.post {
            if (finishing == null && !connected && device.phone == null && current === this) {
                current = null
                device.close()
                offline.close()
                learning.close()
                trips.close()
                trafficKeys.setMethodCallHandler(null)
                fuelPrices.setMethodCallHandler(null)
                car.setMethodCallHandler(null)
                phone.setMethodCallHandler(null)
                engine.destroy()
            }
        }
    }
}
