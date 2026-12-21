package de.nabil.priocar

import android.app.Activity
import android.content.pm.PackageManager
import android.location.Geocoder
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class Device(private val activity: Activity, messenger: BinaryMessenger) {
    // A slow Android geocoder must never delay current warning queries.
    private val preview = Executors.newSingleThreadExecutor()
    private val reader = Executors.newSingleThreadExecutor()
    private val geocoder = Executors.newSingleThreadExecutor()
    private val channel = MethodChannel(messenger, "priocar/device")
    private val authority = "de.blitzer.dashboard.priocar"

    init {
        PanelHub.onStop = { channel.invokeMethod("tripStopped", null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "googleMap" -> result.success(BuildConfig.GOOGLE_MAP)
                "preview" -> preview.execute {
                    val frame = PanelFrame.read(call.arguments as Map<*, *>)
                    val stream = java.io.ByteArrayOutputStream()
                    PanelArt.draw(frame, 640, 384).compress(android.graphics.Bitmap.CompressFormat.PNG, 100, stream)
                    val bytes = stream.toByteArray()
                    activity.runOnUiThread { result.success(bytes) }
                }
                "startTrip" -> {
                    val enabled = TripService.enable(activity)
                    result.success(enabled)
                    if (enabled && android.os.Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED) {
                        activity.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 520)
                    }
                }
                "stopTrip" -> {
                    TripService.disable(activity)
                    result.success(null)
                }
                "panel" -> {
                    TripService.publish(activity, call.arguments as? Map<*, *> ?: emptyMap<String,Any>())
                    result.success(null)
                }
                "playPanel" -> {
                    val browser = PanelHub.media
                    if (call.arguments == true) browser?.play() else browser?.clearCard()
                    result.success(browser != null && PanelHub.latest != null)
                }
                "awake" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) activity.window.addFlags(flag)
                    else activity.window.clearFlags(flag)
                    result.success(null)
                }
                "nearby", "stopCameras" -> reader.execute {
                    val response = try {
                        val args = Bundle()
                        if (call.method == "nearby") {
                            args.putDouble("lat", call.argument<Double>("lat")!!)
                            args.putDouble("lon", call.argument<Double>("lon")!!)
                            args.putFloat("speed", call.argument<Double>("speed")!!.toFloat())
                            call.argument<Double>("heading")?.let { args.putFloat("heading", it.toFloat()) }
                        }
                        localCameras(if (call.method=="nearby") "nearby" else "stop", args)
                    } catch (_: Exception) { null }
                    activity.runOnUiThread { result.success(response) }
                }
                "camera", "street" -> (if (call.method == "camera") reader else geocoder).execute {
                    val value = try {
                        if (call.method == "camera") camera()
                        else street(call.argument<Double>("lat")!!, call.argument<Double>("lon")!!)
                    } catch (_: Exception) { null }
                    activity.runOnUiThread { result.success(value) }
                }
                else -> result.notImplemented()
            }
        }
    }

    // A personal build can include an in-process, non-exported updater.
    // Always check ownership before passing any location to this provider.
    @Suppress("DEPRECATION")
    private fun localCameras(method: String, data: Bundle): String? {
        val name = activity.packageName + ".cameras"
        val owner = activity.packageManager.resolveContentProvider(name, 0) ?: return null
        if (owner.exported || owner.packageName != activity.packageName ||
            owner.applicationInfo.uid != android.os.Process.myUid()) return null
        return activity.contentResolver.call(Uri.parse("content://$name"), method, null, data)?.getString("json")
    }

    @Suppress("DEPRECATION")
    private fun camera(): Map<String, Any>? {
        val pm = activity.packageManager
        val owner = pm.resolveContentProvider(authority, 0) ?: return null
        if (pm.checkSignatures(activity.packageName, owner.packageName) != PackageManager.SIGNATURE_MATCH) return null
        return activity.contentResolver.query(Uri.parse("content://$authority/current"), null, null, null, null)?.use {
            if (!it.moveToFirst()) return@use emptyMap()
            mapOf(
                "lat" to it.getDouble(it.getColumnIndexOrThrow("lat")),
                "lon" to it.getDouble(it.getColumnIndexOrThrow("lon")),
                "street" to it.getString(it.getColumnIndexOrThrow("street")).orEmpty(),
                "speed" to it.getInt(it.getColumnIndexOrThrow("speed")),
                "label" to it.getString(it.getColumnIndexOrThrow("label")).orEmpty(),
                "updated" to it.getLong(it.getColumnIndexOrThrow("updated"))
            )
        }
    }

    @Suppress("DEPRECATION")
    private fun street(lat: Double, lon: Double): String? =
        if (Geocoder.isPresent()) Geocoder(activity).getFromLocation(lat, lon, 1)?.firstOrNull()?.thoroughfare
        else null

    fun close() {
        PanelHub.onStop = null
        TripService.disable(activity)
        channel.setMethodCallHandler(null)
        preview.shutdownNow()
        reader.shutdownNow()
        geocoder.shutdownNow()
    }
}
