package de.nabil.priocar

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.InputType
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import javax.net.ssl.HttpsURLConnection

/** One user-confirmed traffic lookup. No API key, server errors or geometry cross the channel. */
internal class RoutesBridge(
    private val app: Context, messenger: BinaryMessenger, private val phone: () -> Activity?
) {
    private val channel = MethodChannel(messenger, "priocar/routes")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val key = ProtectedKey("de.nabil.priocar.routes.v1", "routes-key.v1")
    private var dialog: AlertDialog? = null
    @Volatile private var generation = 0
    @Volatile private var closed = false
    private var busy = false

    init {
        channel.setMethodCallHandler { call, result ->
            when {
                call.method == "cancel" -> {
                    cancel()
                    result.success(null)
                }
                busy || dialog != null -> result.success("busy")
                call.method == "saved" -> work(result) { key.exists(app) }
                call.method == "delete" -> work(result) { key.clear(app); "deleted" }
                call.method == "setup" -> {
                    val activity = phone()
                    if (activity == null || activity.isFinishing || activity.isDestroyed) result.success("unavailable")
                    else try {
                        setup(activity, result)
                    } catch (_: Exception) {
                        dialog = null
                        result.success("unavailable")
                    }
                }
                call.method == "compare" -> {
                    val request = RoutesRequest.body(call.arguments as? Map<*, *>)
                    val owner = phone()
                    if (request == null || owner == null || !owner.hasWindowFocus()) result.success("cancelled")
                    else {
                        val deadline = SystemClock.elapsedRealtime() + 1500
                        work(result) { ticket ->
                            val credential = key.read(app) ?: return@work "missing"
                            if (NavigationKey.read(app) == credential) return@work "reused"
                            val cert = fingerprint()
                            RoutesRequest.fetch(request, credential, app.packageName, cert) {
                                ticket == generation && !closed && SystemClock.elapsedRealtime() <= deadline
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun work(result: MethodChannel.Result, block: (Int) -> Any) {
        busy = true
        val ticket = generation
        worker.execute {
            val value = try {
                if (ticket == generation && !closed) block(ticket) else "cancelled"
            } catch (_: Exception) {
                "unavailable"
            }
            main.post {
                busy = false
                if (!closed) result.success(if (ticket == generation) value else "cancelled")
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun fingerprint(): String {
        val pm = app.packageManager
        val signature = if (Build.VERSION.SDK_INT >= 28) {
            pm.getPackageInfo(app.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners?.singleOrNull()
        } else {
            pm.getPackageInfo(app.packageName, PackageManager.GET_SIGNATURES).signatures?.singleOrNull()
        }
        val bytes = MessageDigest.getInstance("SHA-1").digest(requireNotNull(signature).toByteArray())
        return bytes.joinToString("") { "%02X".format(it.toInt() and 255) }
    }

    private fun setup(activity: Activity, result: MethodChannel.Result) {
        val cert = fingerprint().chunked(2).joinToString(":")
        val keyBox = EditText(activity).apply {
            setSingleLine(true)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or EditorInfo.IME_ACTION_DONE
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
            isSaveEnabled = false
            hint = "Separater Routes-API-Schlüssel"
        }
        val confirmed = CheckBox(activity).apply {
            text = "Ich habe die Android- und API-Beschränkungen geprüft."
        }
        val fields = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            val pad = (20 * resources.displayMetrics.density).toInt()
            setPadding(pad, pad / 2, pad, 0)
            addView(TextView(activity).apply {
                text = "In Google Cloud nur die Routes API und diese Android-App zulassen. " +
                    "Prüfe, dass andere Apps abgewiesen werden. Verwende einen eigenen Schlüssel " +
                    "für diese Abfrage. Er bleibt verschlüsselt auf dem Gerät.\n\n" +
                    app.packageName + "\nSHA-1\n" + cert
                setTextIsSelectable(true)
            })
            addView(keyBox)
            addView(confirmed)
        }
        val prompt = AlertDialog.Builder(activity)
            .setTitle("Google Maps · Routes API")
            .setView(ScrollView(activity).apply { addView(fields) })
            .setNegativeButton("Abbrechen") { d, _ -> d.cancel() }
            .setPositiveButton("Lokal speichern", null)
            .setOnCancelListener { if (!closed) result.success("cancelled") }
            .setOnDismissListener { keyBox.text.clear(); dialog = null }
            .create()
        prompt.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog = prompt
        prompt.show()
        val save = prompt.getButton(AlertDialog.BUTTON_POSITIVE)
        save.isEnabled = false
        confirmed.setOnCheckedChangeListener { _, checked -> save.isEnabled = checked }
        save.setOnClickListener {
            val value = keyBox.text.toString().trim()
            if (!ProtectedKey.syntax.matches(value)) {
                keyBox.error = "39 Zeichen mit AIza am Anfang erwartet"
            } else {
                prompt.dismiss()
                work(result) {
                    if (NavigationKey.read(app) == value) "reused"
                    else {
                        key.save(app, value)
                        "saved"
                    }
                }
            }
        }
    }

    fun cancel() {
        generation++
        dialog?.cancel()
    }

    fun close() {
        closed = true
        cancel()
        channel.setMethodCallHandler(null)
        worker.shutdownNow()
    }
}

/** Fixed endpoint and response schema. No request URLs or HTTP clients are configurable by Dart. */
internal object RoutesRequest {
    private const val ENDPOINT = "https://routes.googleapis.com/directions/v2:computeRoutes"
    private val duration = Regex("""[0-9]{1,5}(?:\.[0-9]{1,9})?s""")

    fun body(args: Map<*, *>?): String? {
        fun waypoint(lat: String, lng: String): JSONObject? {
            val y = (args?.get(lat) as? Number)?.toDouble() ?: return null
            val x = (args?.get(lng) as? Number)?.toDouble() ?: return null
            if (y !in -90.0..90.0 || x !in -180.0..180.0) return null
            val point = JSONObject().put("latitude", y).put("longitude", x)
            return JSONObject().put("location", JSONObject().put("latLng", point))
        }
        return JSONObject().put("origin", waypoint("lat", "lon") ?: return null)
            .put("destination", waypoint("endLat", "endLon") ?: return null)
            .put("travelMode", "DRIVE").put("routingPreference", "TRAFFIC_AWARE").toString()
    }

    fun parse(text: String): Map<String, Number>? {
        val routes = JSONObject(text).optJSONArray("routes") ?: return null
        if (routes.length() != 1) return null
        val row = routes.optJSONObject(0) ?: return null
        val raw = row.opt("duration") as? String ?: return null
        if (!duration.matches(raw)) return null
        val seconds = raw.dropLast(1).toDoubleOrNull() ?: return null
        val meters = (row.opt("distanceMeters") as? Number)?.toDouble() ?: return null
        if (seconds !in 1.0..86400.0 || meters !in 1.0..5000000.0) return null
        return mapOf("seconds" to seconds, "meters" to meters)
    }

    fun fetch(body: String, key: String, pkg: String, cert: String, current: () -> Boolean): Any {
        val connection = URL(ENDPOINT).openConnection() as HttpsURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.connectTimeout = 4000
            connection.readTimeout = 6000
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("X-Goog-Api-Key", key)
            connection.setRequestProperty("X-Android-Package", pkg)
            connection.setRequestProperty("X-Android-Cert", cert)
            connection.setRequestProperty("X-Goog-FieldMask", "routes.duration,routes.distanceMeters")
            val payload = body.toByteArray(Charsets.UTF_8)
            connection.setFixedLengthStreamingMode(payload.size)
            if (!current()) return "cancelled"
            connection.outputStream.use {
                // A TLS connection can take longer than the stop remains valid.
                if (!current()) return "cancelled"
                it.write(payload)
            }
            return when (connection.responseCode) {
                200 -> connection.inputStream.bufferedReader().use {
                    val chars = CharArray(8192)
                    var size = 0
                    while (size < chars.size) {
                        val count = it.read(chars, size, chars.size - size)
                        if (count < 0) break
                        size += count
                    }
                    if (size == chars.size) "unavailable"
                    else parse(String(chars, 0, size)) ?: "unavailable"
                }
                400, 401, 403 -> "denied"
                429 -> "quota"
                else -> "unavailable"
            }
        } finally {
            connection.disconnect()
        }
    }
}
