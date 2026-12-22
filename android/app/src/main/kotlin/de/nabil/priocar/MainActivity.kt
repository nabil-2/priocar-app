package de.nabil.priocar

import android.content.Intent
import android.content.res.Configuration
import android.os.BadParcelableException
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity(), EventChannel.StreamHandler {
    internal var guidance: GuidanceView? = null
    private var device: Device? = null
    private var access: NavigationAccess? = null
    private var channel: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var pendingShare: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            acceptShare(intent)
        } else {
            // A rotation or process restart must not replay an already consumed intent.
            savedInstanceState.getString(PENDING)?.let { deliver(it) }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        pendingShare?.let { outState.putString(PENDING, it) }
        guidance?.save(outState)
        super.onSaveInstanceState(outState)
    }

    override fun onTrimMemory(level: Int) {
        guidance?.trim(level)
        super.onTrimMemory(level)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        guidance?.configuration(newConfig)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        access?.permissionsResult(code)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptShare(intent)
    }

    private fun acceptShare(intent: Intent) {
        if (intent.action != Intent.ACTION_SEND || intent.type != "text/plain") return
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
        // Text only. Do not dereference stream extras, file paths or ClipData URIs.
        val text = try {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
                ?: intent.clipData?.takeIf { it.itemCount == 1 }?.getItemAt(0)?.text
        } catch (_: BadParcelableException) {
            null
        }
        deliver(text?.takeIf { it.length <= 16384 }?.toString().orEmpty())
    }

    private fun deliver(text: String) {
        // Cold starts can precede Flutter, onboarding and the routing screen.
        val active = sink
        if (active == null) pendingShare = text else active.success(text)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val google = NavigationAccess(this, messenger)
        access = google
        val registry = flutterEngine.platformViewsController.registry
        registry.registerViewFactory("priocar/road", RoadFactory(this, messenger, google))
        registry.registerViewFactory("priocar/guidance", GuidanceFactory(this, google, messenger))
        device = Device(this, flutterEngine.dartExecutor.binaryMessenger)
        channel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "priocar/maps_share")
        channel?.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        pendingShare?.let { events.success(it) }
        pendingShare = null
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        access?.close()
        access = null
        device?.close()
        device = null
        channel?.setStreamHandler(null)
        channel = null
        sink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val PENDING = "priocar.maps.pending"
    }
}
