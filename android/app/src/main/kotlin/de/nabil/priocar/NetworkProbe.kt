package de.nabil.priocar

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import okhttp3.Interceptor
import okhttp3.Request
import okhttp3.Response
import java.io.IOException

/** An explicit opt-in opens one short observation window. No requests,
 * URLs, coordinates, response payloads or timestamps leave this object. */
internal object NetworkProbe {
    private class Window(val start: Long, val usable: Boolean) {
        var success = false
        var failed = false
    }
    @Volatile private var current: Window? = null

    private fun airplane(context: Context) = runCatching {
        Settings.Global.getInt(context.contentResolver, Settings.Global.AIRPLANE_MODE_ON) != 0
    }.getOrNull()

    @Synchronized fun sample(context: Context, enabled: Boolean, preferred: Boolean): Map<String, Boolean> {
        val window = current
        val now = SystemClock.elapsedRealtime()
        val flight = if (enabled) airplane(context) else null
        val usable = flight == false && !preferred
        current = if (enabled) Window(now, usable) else null
        if (!usable || window == null || !window.usable || now - window.start !in 0L..15000L) {
            return mapOf("eligible" to false, "airplane" to (flight == true), "manual" to preferred)
        }
        return mapOf("eligible" to true, "ok" to window.success, "failure" to window.failed)
    }

    /** Observe only ordinary online vector tiles. Ignore cancellation,
     * HTTP errors, local downloads, application caches and rate limits. */
    fun online(chain: Interceptor.Chain, request: Request): Response {
        val window = current
        if (window == null || !window.usable || SystemClock.elapsedRealtime() - window.start > 15000L ||
            !request.url.encodedPath.endsWith(".pbf")) return chain.proceed(request)
        return try {
            val response = chain.proceed(request)
            if (response.networkResponse != null && (response.isSuccessful || response.code == 304)) {
                synchronized(this) { if (current === window) window.success = true }
            }
            response
        } catch (e: IOException) {
            if (!chain.call().isCanceled()) synchronized(this) {
                if (current === window) window.failed = true
            }
            throw e
        }
    }
}
