package de.nabil.priocar

import android.content.Context
import android.content.SharedPreferences
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okio.ByteString.Companion.encodeUtf8
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit

/** Only an explicit list request uses the personal key. Registration and terms:
 * https://creativecommons.tankerkoenig.de/ . Never return the saved key to Dart. */
internal object FuelPrices {
    private const val MAX_BYTES = 1_500_000L
    private const val MIN_INTERVAL = 60_000L
    private val syntax = Regex("[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}")
    // The documented demo returns fictitious prices with the same envelope as
    // real prices. Exclude it before saving or sending, including mixed case.
    private const val DEMO_SHA256 = "90d5b0a26955772ebda61cd86cef90ec4f0a4efd29b8a7099df640bc94a8cc0a"
    internal fun valid(value: String) = syntax.matches(value) &&
        value.lowercase().encodeUtf8().sha256().hex() != DEMO_SHA256

    internal fun storage(alias: String, file: String) = ProtectedKey(alias, file, 36..36, ::valid)
    private val key = storage("de.nabil.priocar.fuel.v1", "fuel-key.v1")
    internal val network by lazy {
        OkHttpClient.Builder()
            .followRedirects(false).followSslRedirects(false)
            .retryOnConnectionFailure(false)
            .connectTimeout(4, TimeUnit.SECONDS)
            .readTimeout(7, TimeUnit.SECONDS)
            .callTimeout(12, TimeUnit.SECONDS)
            .build()
    }

    internal class Failure(val code: String, val seconds: Int? = null) : IOException()

    internal fun area(args: Map<*, *>?): HttpUrl {
        if (args == null || args.size != 3) throw Failure("response")
        val lat = (args["lat"] as? Number)?.toDouble() ?: throw Failure("response")
        val lng = (args["lng"] as? Number)?.toDouble() ?: throw Failure("response")
        val rad = (args["rad"] as? Number)?.toDouble() ?: throw Failure("response")
        if (lat !in -90.0..90.0 || lng !in -180.0..180.0 ||
            rad !in 0.0..25.0 || rad == 0.0) throw Failure("response")
        return HttpUrl.Builder().scheme("https").host("creativecommons.tankerkoenig.de")
            .addPathSegments("json/list.php")
            .addQueryParameter("lat", lat.toString()).addQueryParameter("lng", lng.toString())
            .addQueryParameter("rad", rad.toString()).addQueryParameter("type", "all")
            .addQueryParameter("sort", "dist").build()
    }

    // One device-wide limit survives Flutter engine restarts, process death,
    // credential replacement and clock changes. After reboot, waiting through
    // the first minute of uptime is sufficient even with no wall clock.
    @Synchronized
    internal fun reserve(prefs: SharedPreferences, boot: Int, now: Long) {
        val left = when {
            !prefs.contains("last") -> 0L
            prefs.getInt("boot", -1) != boot -> MIN_INTERVAL - now
            else -> MIN_INTERVAL - (now - prefs.getLong("last", 0L)).coerceAtLeast(0L)
        }
        if (left > 0) throw Failure("limit", ((left + 999) / 1000).toInt())
        if (!prefs.edit().putInt("boot", boot).putLong("last", now).commit()) throw Failure("storage")
    }

    private val fields = listOf("id", "name", "brand", "street", "houseNumber", "postCode",
        "place", "lat", "lng", "dist", "e5", "e10", "diesel", "isOpen")

    internal fun read(response: Response, token: String): String {
        when (response.code) {
            200 -> Unit
            401, 403 -> throw Failure("invalid")
            429 -> throw Failure("limit", 60)
            in 500..599 -> throw Failure("offline")
            else -> throw Failure("response")
        }
        val body = response.body ?: throw Failure("response")
        val source = body.source()
        if (body.contentLength() > MAX_BYTES || source.request(MAX_BYTES + 1)) throw Failure("response")
        val json = try {
            JSONObject(source.readUtf8())
        } catch (_: org.json.JSONException) {
            throw Failure("response")
        }
        if (json.opt("ok") != true) {
            val reason = json.optString("message").lowercase()
            if ("limit" in reason || "too many" in reason || "zu viele" in reason) throw Failure("limit", 60)
            if ("key" in reason || "schlüssel" in reason || "token" in reason) throw Failure("invalid")
            throw Failure("response")
        }
        if (json.opt("status") != "ok" || json.opt("data") != "MTS-K" ||
            json.has("demo") || json.has("message")) throw Failure("response")
        val rows = json.optJSONArray("stations") ?: throw Failure("response")
        val clean = JSONArray()
        for (i in 0 until rows.length()) {
            val row = rows.optJSONObject(i) ?: throw Failure("response")
            val station = JSONObject()
            for (field in fields) {
                when (val value = row.opt(field)) {
                    is Number, is Boolean, is String -> station.put(field, value)
                }
            }
            clean.put(station)
        }
        // Check the decoded fields too, in case the service escaped an echo.
        val result = JSONObject().put("ok", true).put("status", "ok").put("data", "MTS-K")
            .put("stations", clean).toString()
        if (result.contains(token, ignoreCase = true)) throw Failure("response")
        return result
    }

    private fun list(app: Context, args: Map<*, *>?): String {
        val area = area(args)
        val token = key.read(app) ?: throw Failure("invalid")
        val prefs = app.getSharedPreferences("fuel-rate", Context.MODE_PRIVATE)
        val boot = Settings.Global.getInt(app.contentResolver, Settings.Global.BOOT_COUNT)
        val admitted = SystemClock.elapsedRealtime()
        reserve(prefs, boot, admitted)
        try {
            // Keep the key out of proxy selection and add it only on the TLS
            // connection. Block status-driven replays (e.g. 503 Retry-After: 0).
            var sent = false
            val client = network.newBuilder().addNetworkInterceptor { chain ->
                val request = chain.request()
                if (sent || request.url != area) throw IOException()
                // Include TLS setup time in the interval between real GETs.
                synchronized(this) {
                    if (prefs.getLong("last", -1L) != admitted) throw Failure("limit", 60)
                    if (!prefs.edit().putLong("last", SystemClock.elapsedRealtime()).commit()) {
                        throw Failure("storage")
                    }
                }
                sent = true
                val url = area.newBuilder().addQueryParameter("apikey", token).build()
                chain.proceed(request.newBuilder().url(url).build())
            }.build()
            val request = Request.Builder().url(area).header("Cache-Control", "no-store")
                .header("Accept", "application/json").build()
            return client.newCall(request).execute().use { read(it, token) }
        } catch (e: Failure) {
            throw e
        } catch (_: IOException) {
            throw Failure("offline")
        } catch (_: Exception) {
            throw Failure("response")
        }
    }

    fun attach(context: Context, messenger: BinaryMessenger): MethodChannel {
        val app = context.applicationContext
        val channel = MethodChannel(messenger, "priocar/fuel_prices", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue())
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> result.success(key.read(app) != null)
                    "save" -> {
                        val value = (call.arguments as? String)?.trim()
                        if (value == null || !valid(value)) throw Failure("invalid")
                        key.save(app, value)
                        result.success(true)
                    }
                    "clear" -> {
                        key.clear(app)
                        result.success(false)
                    }
                    "list" -> result.success(list(app, call.arguments as? Map<*, *>))
                    else -> result.notImplemented()
                }
            } catch (e: Failure) {
                // No upstream diagnostics, URLs or response text cross the channel.
                result.error(e.code, null, e.seconds)
            } catch (_: Exception) {
                result.error("storage", null, null)
            }
        }
        return channel
    }
}
