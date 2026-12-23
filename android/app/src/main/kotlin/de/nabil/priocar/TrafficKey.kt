package de.nabil.priocar

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** Optional TomTom token, isolated from both Google credentials. This checks
 * only the local token syntax. Saving never sends a validation request. */
internal object TrafficKey {
    private val syntax = Regex("[A-Za-z0-9_-]{16,128}")
    internal fun valid(token: String) = syntax.matches(token) && !token.startsWith("AIza")

    internal fun storage(alias: String, file: String) = ProtectedKey(alias, file, 16..128, ::valid)
    private val key = storage("de.nabil.priocar.traffic.tomtom.v1", "tomtom-traffic-key.v1")

    /** Only the native traffic client can retrieve the plaintext. Run on a worker. */
    fun read(context: Context): String? = key.read(context)

    fun save(context: Context, token: String) {
        key.save(context, token.trim())
        TomTomFlow.reset()
    }

    fun clear(context: Context) {
        try {
            key.clear(context)
        } finally {
            // Invalidate in-flight requests even if hardware key deletion
            // failed after the encrypted credential file was removed.
            TomTomFlow.reset()
        }
    }

    fun attach(context: Context, messenger: BinaryMessenger): MethodChannel {
        val app = context.applicationContext
        val channel = MethodChannel(messenger, "priocar/traffic", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue())
        // The default background queue is serial. A status call queued after
        // save/clear observes the completed edit without blocking the UI.
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> result.success(read(app) != null)
                    "issue" -> result.success(TomTomFlow.issue())
                    "save" -> {
                        val token = (call.arguments as? String)?.trim()
                        if (token == null || !valid(token)) {
                            result.error("invalid", "Ungültiges Schlüsselformat.", null)
                        } else {
                            save(app, token)
                            result.success(true)
                        }
                    }
                    "clear" -> {
                        clear(app)
                        result.success(false)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                // Keep Android Keystore diagnostics and credential material off
                // the Flutter channel. A storage error differs from no key.
                result.error("storage", "Kein Zugriff auf den Schlüsselspeicher.", null)
            }
        }
        return channel
    }
}
