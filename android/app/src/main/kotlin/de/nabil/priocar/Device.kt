package de.nabil.priocar

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.content.pm.PackageManager
import android.location.Geocoder
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class Device(private val app: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val chime = GreenTone(app)
    private val routes = RoutesBridge(app, messenger) { phone }
    private var prompt: CarVoice? = null
    private val promptTimeout = Runnable { cancelManeuver() }
    var phone: Activity? = null
        set(value) {
            if (field != null && field !== value) {
                routes.cancel()
                cancelManeuver()
            }
            field = value
            if (awake) value?.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            if (secure) value?.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    private var awake = false
    private var secure = false
    @Volatile private var cameraSession = 0
    private var camerasRequested = false
    // A slow Android geocoder must never delay current warning queries.
    private val preview = Executors.newSingleThreadExecutor()
    private val reader = Executors.newSingleThreadExecutor()
    private val geocoder = Executors.newSingleThreadExecutor()
    private val flowReader = Executors.newSingleThreadExecutor()
    private val channel = MethodChannel(messenger, "priocar/device")

    internal val vehicle = VehicleInputs(app, channel)
    private val displays get() = (phone as? MainActivity)?.displays

    fun inPicture() = channel.invokeMethod("phonePicture", null)

    init {
        reader.execute { removeRetiredCredential(app) }
        DriveIndicator.clear(app)
        PanelHub.onDisplay = { data, frame -> displays?.sample(data, frame) }
        PanelHub.onStop = {
            vehicle.refresh()
            channel.invokeMethod("tripStopped", null)
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "vehicleReady" -> {
                    vehicle.ready()
                    result.success(null)
                }
                "vehicleStatus" -> result.success(vehicle.status())
                "roadFlow" -> {
                    val args = call.arguments as? Map<*, *>
                    val lat = (args?.get("lat") as? Number)?.toDouble() ?: Double.NaN
                    val lon = (args?.get("lon") as? Number)?.toDouble() ?: Double.NaN
                    TrafficFlow.roadFlow(this, lat, lon) { snapshot ->
                        if (snapshot == null) result.success(emptyList<Any>())
                        else flowReader.execute {
                            // MethodChannel also encodes the potentially large
                            // typed arrays on this worker, away from GPS updates.
                            val segments = runCatching { snapshot.roadFlow(System.currentTimeMillis()) }
                                .getOrNull().orEmpty()
                            if (!flowReader.isShutdown) result.success(segments)
                        }
                    }
                }
                "repeatManeuver" -> {
                    repeatManeuver(call.arguments as? String)
                    result.success(null)
                }
                "cancelManeuver" -> {
                    cancelManeuver()
                    result.success(null)
                }
                "greenChime" -> {
                    (call.arguments as? Number)?.toLong()?.let(chime::play)
                    result.success(null)
                }
                "preview" -> preview.execute {
                    val frame = PanelFrame.read(call.arguments as Map<*, *>)
                    val stream = java.io.ByteArrayOutputStream()
                    PanelArt.draw(frame, 640, 384).compress(android.graphics.Bitmap.CompressFormat.PNG, 100, stream)
                    val bytes = stream.toByteArray()
                    main.post { result.success(bytes) }
                }
                "parkingTimer" -> result.success(ParkingReminder.open(phone, call.arguments as? Int))
                "tripNotificationsEnabled" -> result.success(TripNotice.enabled(app))
                "openTripNotifications" -> {
                    val activity = phone
                    result.success(activity != null && TripNotice.openSettings(activity))
                }
                "displayStatus" -> result.success(displays?.status())
                "displaySettings" -> result.success(displays?.open(call.arguments as? String ?: "") == true)
                "startTrip" -> {
                    val activity = phone
                    val automatic = call.arguments as? Map<*, *>
                    val enabled = activity != null && (automatic == null || displays?.accepts(automatic) == true)
                        && TripService.enable(activity)
                    vehicle.refresh()
                    result.success(enabled)
                    if (enabled && android.os.Build.VERSION.SDK_INT >= 33 &&
                        app.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED) {
                        // Location can still run when Android declines to show the
                        // optional notification prompt during an Activity change.
                        try {
                            activity.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 520)
                        } catch (_: RuntimeException) { }
                    }
                }
                "stopTrip" -> {
                    TripService.disable(app)
                    vehicle.refresh()
                    result.success(null)
                }
                "panel" -> {
                    val data = call.arguments as? Map<*, *> ?: emptyMap<String,Any>()
                    TripService.publish(app, data)
                    // Report effective OS access instead of treating a stored
                    // preference as permission to keep background GPS running.
                    result.success(when {
                        PanelHub.media?.activeToken != null -> "media"
                        data["automatic"] == true -> displays?.accepts(data) == true
                        else -> null
                    })
                }
                "playPanel" -> {
                    val browser = PanelHub.media
                    if (call.arguments == true) browser?.play() else browser?.clearCard()
                    result.success(browser != null && PanelHub.latest != null)
                }
                "secure" -> {
                    val flag = WindowManager.LayoutParams.FLAG_SECURE
                    secure = call.arguments == true
                    if (secure) phone?.window?.addFlags(flag)
                    else phone?.window?.clearFlags(flag)
                    displays?.refresh()
                    result.success(null)
                }
                "awake" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    awake = call.arguments == true
                    if (awake) phone?.window?.addFlags(flag)
                    else phone?.window?.clearFlags(flag)
                    result.success(null)
                }
                "stopCameras" -> {
                    stopCameras()
                    result.success(null)
                }
                "mapCameras" -> {
                    // This is a local viewport read, even when both warning
                    // sources are off. Do not pass GPS or updater arguments.
                    val session = cameraSession
                    val requestedAt = android.os.SystemClock.elapsedRealtimeNanos()
                    preview.execute {
                        val response = try {
                            val args = Bundle()
                            args.putLong("requestedAtNanos", requestedAt)
                            args.putDoubleArray("bounds", cameraBounds(call.argument<Any>("bounds")))
                            args.putBoolean("includeMobile", call.argument<Boolean>("includeMobile") == true)
                            if (session != cameraSession) null else localCameras("mapCameras", args)?.let {
                                mapOf("fixed" to it.getDoubleArray("fixed"),
                                    "reports" to it.getDoubleArray("reports"),
                                    "mobile" to it.getLong("mobile", 0L))
                            }
                        } catch (_: Exception) { null }
                        result.success(response.takeIf { session == cameraSession })
                    }
                }
                "nearby", "routeCameras" -> {
                    val session = cameraSession
                    val route = call.method == "routeCameras"
                    val requestedAt = android.os.SystemClock.elapsedRealtimeNanos()
                    camerasRequested = true
                    reader.execute {
                        val response = try {
                            val args = Bundle()
                            args.putLong("requestedAtNanos", requestedAt)
                            args.putDouble("lat", call.argument<Double>("lat")!!)
                            args.putDouble("lon", call.argument<Double>("lon")!!)
                            args.putFloat("speed", call.argument<Double>("speed")!!.toFloat())
                            call.argument<Double>("heading")?.let { args.putFloat("heading", it.toFloat()) }
                            if (route) {
                                args.putDoubleArray("bounds", cameraBounds(call.argument<Any>("bounds")))
                                args.putBoolean("refresh", call.argument<Boolean>("refresh") == true)
                            }
                            if (session == cameraSession) localCameras(call.method, args)?.getString("json") else null
                        } catch (_: Exception) { null }
                        // MethodChannel.Result accepts worker-thread replies. Keep
                        // encoding a cross-country snapshot off the UI thread.
                        if (route) result.success(response.takeIf { session == cameraSession })
                        else main.post { result.success(response.takeIf { session == cameraSession }) }
                    }
                }
                "street" -> geocoder.execute {
                    val value = try {
                        street(call.argument<Double>("lat")!!, call.argument<Double>("lon")!!)
                    } catch (_: Exception) { null }
                    main.post { result.success(value) }
                }
                else -> result.notImplemented()
            }
        }
    }

    // This one-shot voice is independent of the Android Auto guidance session.
    // Flutter cancels it when the maneuver changes or the fix expires.
    private fun repeatManeuver(text: String?) {
        val activity = phone ?: return
        if (!activity.hasWindowFocus() || text.isNullOrBlank() ||
            text.length > 120 || '·' in text) return
        val requested = SystemClock.elapsedRealtime()
        val voice = prompt ?: CarVoice(app).also { prompt = it }
        main.removeCallbacks(promptTimeout)
        main.postDelayed(promptTimeout, 8000)
        voice.repeat(text) {
            phone === activity && activity.hasWindowFocus() &&
                SystemClock.elapsedRealtime() - requested < 1500
        }
    }

    private fun cancelManeuver() {
        main.removeCallbacks(promptTimeout)
        prompt?.close()
        prompt = null
    }

    // The local provider handles stop synchronously without a database read.
    // Never queue an opt-out behind a lookup or drop it during engine shutdown.
    private fun stopCameras() {
        if (!camerasRequested) return
        camerasRequested = false
        cameraSession++
        try {
            localCameras("stop", Bundle.EMPTY)
        } catch (_: Exception) {
            // The updater is absent in the standard build.
        }
    }

    private fun cameraBounds(input: Any?): DoubleArray {
        val bounds = when (input) {
            is DoubleArray -> input
            is List<*> -> {
                require(input.size == 4)
                DoubleArray(4) { (input[it] as Number).toDouble() }
            }
            else -> throw IllegalArgumentException()
        }
        require(bounds.size == 4 && bounds[0] in -90.0..90.0 && bounds[2] in bounds[0]..90.0 &&
            bounds[1] in -180.0..180.0 && bounds[3] in -180.0..180.0)
        return bounds
    }

    // A personal build can include an in-process, non-exported updater.
    // Always check ownership before passing any location to this provider.
    @Suppress("DEPRECATION")
    private fun localCameras(method: String, data: Bundle): Bundle? {
        val name = app.packageName + ".cameras"
        val owner = app.packageManager.resolveContentProvider(name, 0) ?: return null
        if (owner.exported || owner.packageName != app.packageName ||
            owner.applicationInfo.uid != android.os.Process.myUid()) return null
        return app.contentResolver.call(Uri.parse("content://$name"), method, null, data)
    }

    @Suppress("DEPRECATION")
    private fun street(lat: Double, lon: Double): String? =
        if (Geocoder.isPresent()) Geocoder(app).getFromLocation(lat, lon, 1)?.firstOrNull()?.thoroughfare
        else null

    fun close() {
        cancelManeuver()
        vehicle.close()
        routes.close()
        chime.close()
        PanelHub.onStop = null
        PanelHub.onDisplay = null
        TripService.disable(app)
        channel.setMethodCallHandler(null)
        TrafficFlow.cancelRoadFlow(this)
        flowReader.shutdownNow()
        stopCameras()
        preview.shutdownNow()
        reader.shutdownNow()
        geocoder.shutdownNow()
    }
}
