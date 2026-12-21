package de.nabil.priocar

import android.app.Activity
import android.content.pm.PackageManager
import android.location.Geocoder
import android.net.Uri
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class Device(private val activity: Activity, messenger: BinaryMessenger) {
    // A slow Android geocoder must never delay current warning queries.
    private val reader = Executors.newSingleThreadExecutor()
    private val geocoder = Executors.newSingleThreadExecutor()
    private val channel = MethodChannel(messenger, "priocar/device")
    private val authority = "de.blitzer.dashboard.priocar"

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "awake" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) activity.window.addFlags(flag)
                    else activity.window.clearFlags(flag)
                    result.success(null)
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
        channel.setMethodCallHandler(null)
        reader.shutdownNow()
        geocoder.shutdownNow()
    }
}
