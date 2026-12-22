package de.nabil.priocar

import android.app.Activity
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Bundle
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// The launcher dispatches a shortcut as its publisher. The non-exported
// entry point is the only writer. MainActivity never trusts intent extras
// or a share URL to trigger automatic navigation to a private destination.
class CommuteActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val kind = intent.action
            if (savedInstanceState != null || kind !in targets ||
                intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
            pending = kind
            created = SystemClock.elapsedRealtime()
            startActivity(Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
        } catch (_: RuntimeException) {
            pending = null
        } finally {
            finish()
        }
    }

    companion object {
        internal val targets = mapOf(
            "home" to ("Nach Hause" to R.drawable.shortcut_home),
            "work" to ("Zur Arbeit" to R.drawable.shortcut_work)
        )
        private var pending: String? = null
        private var created = 0L
        internal fun take(): String? {
            val kind = pending
            pending = null
            return kind?.takeIf { SystemClock.elapsedRealtime() - created in 0L..30000L }
        }
    }
}

internal class CommuteShortcuts(private val phone: MainActivity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "priocar/commute")
    private val manager = phone.getSystemService(ShortcutManager::class.java)
    private var resumed = false
    private var ready = false
    private var published = false

    private fun shortcut(kind: String): ShortcutInfo {
        val (label, icon) = CommuteActivity.targets.getValue(kind)
        return ShortcutInfo.Builder(phone, "commute.$kind")
            .setShortLabel(label)
            .setIcon(Icon.createWithResource(phone, icon))
            .setIntent(Intent(phone, CommuteActivity::class.java).setAction(kind))
            .build()
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    ready = true
                    result.success(null)
                    deliver()
                }
                "pin" -> {
                    val kind = call.arguments as? String
                    result.success(runCatching {
                        resumed && kind != null && kind in CommuteActivity.targets &&
                            manager.isRequestPinShortcutSupported &&
                            manager.requestPinShortcut(shortcut(kind), null)
                    }.getOrDefault(false))
                }
                "tripReady" -> result.success(when {
                    !resumed || !phone.hasWindowFocus() -> "pending"
                    !TripService.requested -> "failed"
                    !TripService.started -> "pending"
                    !TripNotice.enabled(phone) -> "blocked"
                    else -> "ready"
                })
                else -> result.notImplemented()
            }
        }
    }

    fun resume() {
        resumed = true
        deliver()
        if (!published) {
            published = true
            runCatching {
                val known = manager.dynamicShortcuts.map { it.id }
                val missing = CommuteActivity.targets.keys.filter { "commute.$it" !in known }
                if (missing.isNotEmpty()) manager.addDynamicShortcuts(missing.map(::shortcut))
            }
        }
    }

    private fun deliver() {
        if (ready && resumed) CommuteActivity.take()?.let { channel.invokeMethod("launch", it) }
    }

    fun pause() { resumed = false }
    fun close() { channel.setMethodCallHandler(null) }
}
