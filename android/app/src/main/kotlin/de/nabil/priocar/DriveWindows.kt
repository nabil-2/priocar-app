package de.nabil.priocar

import android.app.Activity
import android.app.AppOpsManager
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import android.util.Rational
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout

/** Lives exactly as long as the phone activity, never the projected screen. */
internal class DriveWindows(private val host: Activity) {
    private val indicator = DriveIndicator(host)
    private var mini: DriveMini? = null
    private var options = DisplayOptions()
    private var frame = DriveGlance()
    private var inBackground = false
    private var inPicture = false
    private var enabled = false
    private var suspended = false
    private var supported = host.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    private var alive = true
    private val privateScreen get() =
        host.window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0
    private val driving get() = alive && TripService.requested && !privateScreen && !suspended

    @Suppress("DEPRECATION")
    private fun permitted(): Boolean = supported && runCatching {
        val ops = host.getSystemService(AppOpsManager::class.java)
        val mode = if (Build.VERSION.SDK_INT >= 29) ops.unsafeCheckOpNoThrow(
            AppOpsManager.OPSTR_PICTURE_IN_PICTURE, Process.myUid(), host.packageName)
        else ops.checkOpNoThrow(AppOpsManager.OPSTR_PICTURE_IN_PICTURE, Process.myUid(), host.packageName)
        mode == AppOpsManager.MODE_ALLOWED || mode == AppOpsManager.MODE_DEFAULT
    }.getOrDefault(false)

    fun accepts(data: Map<*, *>): Boolean {
        val next = DisplayOptions.read(data)
        return alive && (next.picture && permitted() ||
            next.indicator == Indicator.STATUS && indicator.allowed() ||
            next.indicator == Indicator.CAPSULE && android.provider.Settings.canDrawOverlays(host))
    }

    fun status() = indicator.status() + mapOf(
        "picture" to supported,
        "pictureAllowed" to permitted()
    )

    fun open(which: String): Boolean {
        // Grant dialogs should not themselves create a floating window.
        suspended = true
        refresh()
        val ok = indicator.open(which)
        if (!ok) { suspended = false; refresh() }
        return ok
    }

    fun sample(data: Map<*, *>?, panel: PanelFrame?) {
        if (!alive) return
        if (data != null && panel != null) {
            options = DisplayOptions.read(data)
            frame = DriveGlance.read(data, panel)
        } else {
            // Expired heartbeat. Retain the display choice while the service
            // waits for a new timestamp, never retain directions or a phase.
            frame = DriveGlance()
            if (!TripService.requested) options = DisplayOptions()
        }
        refresh()
    }

    private fun params(auto: Boolean) = PictureInPictureParams.Builder()
        .setAspectRatio(Rational(5,3))
        .apply {
            if (Build.VERSION.SDK_INT >= 31) {
                setAutoEnterEnabled(auto)
                setSeamlessResizeEnabled(false)
            }
        }.build()

    fun refresh() {
        if (!alive) return
        val driving = driving
        val want = driving && options.picture && supported
        if (want != enabled) {
            enabled = want && permitted()
            if (supported) {
                try { host.setPictureInPictureParams(params(enabled)) }
                catch (_: RuntimeException) { enabled = false }
            }
        }
        if (!driving && inPicture) {
            mini?.glance = DriveGlance()
            if (!TripService.requested) runCatching { host.moveTaskToBack(true) }
        } else {
            mini?.glance = if (driving) frame else DriveGlance()
        }
        if (driving && (inBackground || inPicture)) indicator.show(frame, options)
        else indicator.hide()
    }

    fun resume() {
        suspended = false
        inBackground = false
        if (!host.isInPictureInPictureMode) {
            inPicture = false
            hideMini()
        }
        if (enabled && !permitted()) {
            enabled = false
            runCatching { host.setPictureInPictureParams(params(false)) }
        }
        refresh()
    }

    fun stopped() {
        inBackground = true
        refresh()
    }

    fun leave() {
        if (!enabled || !driving || host.isFinishing || host.isDestroyed ||
            host.isInPictureInPictureMode || Build.VERSION.SDK_INT >= 31) return
        try {
            if (host.enterPictureInPictureMode(params(true))) transitioning()
        } catch (_: RuntimeException) {
            // e.g. PiP has just been disabled in system settings.
        }
    }

    fun transitioning() {
        if (enabled && driving && mini == null) {
            val view = DriveMini(host)
            view.glance = frame
            host.addContentView(view, FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            mini = view
        }
    }

    fun picture(value: Boolean) {
        inPicture = value
        if (value) transitioning() else hideMini()
        refresh()
    }

    private fun hideMini() {
        mini?.let { view ->
            view.visibility = View.GONE
            (view.parent as? ViewGroup)?.removeView(view)
        }
        mini = null
    }

    fun dispose() {
        alive = false
        hideMini()
        indicator.hide()
    }
}
