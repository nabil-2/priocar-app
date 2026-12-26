package de.nabil.priocar

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity(), EventChannel.StreamHandler {
    internal val displays by lazy { DriveWindows(this) }
    private lateinit var runtime: DriveRuntime
    private var commute: CommuteShortcuts? = null
    private var learningFiles: LearningFiles? = null
    private var channel: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var pendingShare: String? = null

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        runtime = DriveRuntime.get(context)
        return runtime.engine
    }

    override fun shouldDestroyEngineWithHost() = false

    override fun onResume() {
        super.onResume()
        if (runtime.connected) ProjectionLocation.enable(this)
    }

    override fun onPostResume() {
        super.onPostResume()
        runtime.screen(this, true)
        displays.resume()
        commute?.resume()
    }

    override fun onStop() {
        displays.stopped()
        runtime.screen(this, false)
        super.onStop()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        displays.leave()
    }

    override fun onPictureInPictureModeChanged(value: Boolean, config: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(value, config)
        displays.picture(value)
        if (value) runtime.inPicture(this)
    }

    @android.annotation.TargetApi(31)
    override fun onPictureInPictureUiStateChanged(state: android.app.PictureInPictureUiState) {
        super.onPictureInPictureUiStateChanged(state)
        if (Build.VERSION.SDK_INT >= 35 && state.isTransitioningToPip) displays.transitioning()
    }

    override fun onPause() {
        commute?.pause()
        super.onPause()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 15+ already allows full-bleed non-floating windows.
        // Earlier versions need an explicit request in landscape.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                    LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                else LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        if (savedInstanceState == null) {
            acceptShare(intent)
        } else {
            // A rotation or process restart must not replay an already consumed intent.
            savedInstanceState.getString(PENDING)?.let { deliver(it) }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        pendingShare?.let { outState.putString(PENDING, it) }
        super.onSaveInstanceState(outState)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (hasWindowFocus()) runtime.screen(this, true)
        if (runtime.connected) ProjectionLocation.enable(this)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (learningFiles?.onResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptShare(intent)
    }

    private fun acceptShare(intent: Intent) {
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
        CarDestination.from(intent)?.let { target ->
            val query = if (target.lat == null) target.name else {
                val point = "${target.lat},${target.lon}"
                if (target.name == "${target.lat}, ${target.lon}") point else "$point(${target.name})"
            }
            deliver("geo:0,0?q=" + android.net.Uri.encode(query))
            return
        }
        if (intent.action != Intent.ACTION_SEND || intent.type != "text/plain") return
        // Text only. Do not dereference stream extras, file paths or ClipData URIs.
        val text = try {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
                ?: intent.clipData?.takeIf { it.itemCount == 1 }?.getItemAt(0)?.text
        } catch (_: RuntimeException) {
            // Some senders supply a parcelled object instead of text.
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
        learningFiles = LearningFiles(this, messenger)
        commute = CommuteShortcuts(this, messenger)
        channel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "priocar/maps_share")
        channel?.setStreamHandler(this)
        runtime.bindPhone(this)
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
        displays.dispose()
        learningFiles?.close()
        learningFiles = null
        commute?.close()
        commute = null
        runtime.unbindPhone(this)
        channel?.setStreamHandler(null)
        channel = null
        sink = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val PENDING = "priocar.maps.pending"
    }
}
