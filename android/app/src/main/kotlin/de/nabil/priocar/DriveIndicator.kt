package de.nabil.priocar

import android.app.*
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.LinearLayout
import kotlin.math.min
import kotlin.math.roundToInt

/** Display coordinates. A side camera pushes Android's clock towards the
 * middle. Put both values below the bar on those devices and wide notches. */
internal data class CapsuleLayout(
    val width: Int, val height: Int, val gap: Int, val offset: Int, val top: Int
) {
    companion object {
        fun fit(width: Int, density: Float, status: Int, camera: Rect?): CapsuleLayout? {
            fun dp(n: Int) = (n*density).roundToInt()
            val sensor = camera?.takeUnless { it.isEmpty }
            val mid = sensor?.centerX() ?: width/2
            val gap = if (sensor == null) dp(8) else maxOf(dp(28), sensor.width() + dp(8))
            // System UI does not expose per-icon bounds. On a 360 dp display
            // the standard mobile, Wi-Fi and battery group already uses 111 dp.
            val room = 2 * (min(mid, width-mid) - dp(115))
            val full = min(room, dp(157) + gap)
            val centered = mid in width*4/10..width*6/10
            if (centered && gap <= dp(72) && full >= gap + dp(96)) {
                return CapsuleLayout(full, status.coerceIn(dp(28),dp(44)),gap,mid-width/2,0)
            }
            val compact = min(width-dp(12),dp(172))
            if (compact < dp(112)) return null
            return CapsuleLayout(compact,dp(30),dp(8),0,
                maxOf(status,sensor?.bottom ?: 0)+dp(3))
        }
    }
}

/** Fit the entire value including the unit. Single-line Android text fields
 * can scroll instead of shrinking, leaving the last glyph outside the slot. */
internal class CapsuleValue(context: Context, private val camera: Boolean = false) : android.view.View(context) {
    private val pen = android.text.TextPaint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        typeface = android.graphics.Typeface.DEFAULT_BOLD
        textAlign = android.graphics.Paint.Align.CENTER
    }
    var text = ""
        set(value) {
            if (field == value) return
            field = value
            invalidate()
        }

    override fun onDraw(canvas: android.graphics.Canvas) {
        val density = resources.displayMetrics.density
        val usable = width - 7f * density
        if (usable <= 0f || text.isEmpty()) return
        pen.textSize = min(17f * density, height * .63f)
        if (camera) {
            canvas.cameraDistance(text, pen, width * .5f, height * .5f, pen.textSize, usable)
            return
        }
        val factor = min(1f, usable / pen.measureText(text).coerceAtLeast(1f))
        canvas.save()
        canvas.translate(width*.5f, height*.5f)
        canvas.scale(factor, factor)
        canvas.drawText(text, 0f, -(pen.ascent()+pen.descent())*.5f, pen)
        canvas.restore()
    }
}

/** A separate, silent, standard-style notification is necessary for promotion.
 * Its removal must never cancel the ordinary expandable foreground notification. */
internal class DriveIndicator(private val host: Activity) {
    private val manager = host.getSystemService(NotificationManager::class.java)
    private var shown: Triple<String,String,String>? = null
    private var renewedAt = 0L
    private var channelReady = false
    private var capsule: LinearLayout? = null
    private var layout: CapsuleLayout? = null
    private var blocked = false

    private fun channelAllows() =
        (manager.getNotificationChannel(CHANNEL)?.importance ?: NotificationManager.IMPORTANCE_LOW) >=
            NotificationManager.IMPORTANCE_LOW

    fun allowed(): Boolean = Build.VERSION.SDK_INT >= 36 && runCatching {
        manager.areNotificationsEnabled() && manager.canPostPromotedNotifications() && channelAllows()
    }.getOrDefault(false)

    fun status(): Map<String, Boolean> {
        val supported = Build.VERSION.SDK_INT >= 36
        val active = if (shown != null && supported) runCatching {
            manager.activeNotifications.firstOrNull { it.id == ID }?.notification
        }.getOrNull() else null
        return mapOf(
            "live" to supported,
            "promotions" to allowed(),
            "overlay" to Settings.canDrawOverlays(host),
            "promoted" to (active != null && supported &&
                active.flags and Notification.FLAG_PROMOTED_ONGOING != 0),
            "blocked" to blocked
        )
    }

    fun open(which: String): Boolean {
        val uri = Uri.fromParts("package", host.packageName, null)
        val intent = when (which) {
            "picture" -> Intent("android.settings.PICTURE_IN_PICTURE_SETTINGS", uri)
            "capsule" -> Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, uri)
            "status" -> if (Build.VERSION.SDK_INT >= 36) {
                when {
                    !manager.areNotificationsEnabled() -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    !channelAllows() ->
                        Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
                    else -> Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS)
                }.putExtra(Settings.EXTRA_APP_PACKAGE, host.packageName)
            } else return false
            else -> return false
        }
        return try {
            host.startActivity(intent)
            true
        } catch (_: RuntimeException) {
            runCatching { host.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri)) }.isSuccess
        }
    }

    fun show(frame: DriveGlance, options: DisplayOptions) {
        if (options.indicator != Indicator.CAPSULE) hideCapsule()
        if (options.indicator != Indicator.STATUS) cancel()
        try {
            when (options.indicator) {
                Indicator.STATUS -> if (allowed()) post(frame, options) else cancel()
                Indicator.CAPSULE -> if (Settings.canDrawOverlays(host) &&
                    !host.getSystemService(KeyguardManager::class.java).isKeyguardLocked &&
                    host.getSystemService(PowerManager::class.java).isInteractive)
                    place(frame) else hideCapsule()
                Indicator.OFF -> Unit
            }
        } catch (_: RuntimeException) {
            // OEM shells may revoke notification or overlay access mid-trip.
            blocked = true
            hide()
        }
    }

    private fun post(frame: DriveGlance, options: DisplayOptions) {
        if (Build.VERSION.SDK_INT < 36) return
        val icon = if (options.useSignal) R.drawable.panel_symbol else R.drawable.camera_symbol
        val chip = if (options.useSignal) frame.signal else frame.camera
        val title = if (frame.turn != null) "PrioCar · Navigation" else "PrioCar · Freie Fahrt"
        val body = if (frame.fixed) "${frame.signal}     Blitzer ${frame.camera}" else "Warte auf GPS"
        val next = Triple(chip, title, body)
        val now = SystemClock.elapsedRealtime()
        if (shown == next && now-renewedAt < 1200L) return
        if (!channelReady) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Live-Anzeige",
                NotificationManager.IMPORTANCE_LOW).apply {
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            })
            channelReady = true
        }
        val open = PendingIntent.getActivity(host, ID,
            Intent(host, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        // AndroidX NotificationCompat.EXTRA_REQUEST_PROMOTED_ONGOING. Standard
        // Android 16 SDK exposes the critical text API, but not a promotion setter.
        val request = Bundle().apply { putBoolean("android.requestPromotedOngoing", true) }
        val notification = Notification.Builder(host, CHANNEL)
            .setSmallIcon(icon)
            .setCategory(Notification.CATEGORY_NAVIGATION)
            .setContentTitle(title).setContentText(body)
            .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false)
            .setLocalOnly(true)
            // This notice is independent of the foreground service. Even on
            // process death the system must expire a stale countdown.
            .setTimeoutAfter(3000L)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(Notification.Builder(host,CHANNEL)
                .setSmallIcon(R.drawable.panel_symbol).setContentTitle("PrioCar · Fahrt aktiv")
                .setShowWhen(false).build())
            .setContentIntent(open)
            .addExtras(request).setShortCriticalText(chip)
            .build()
        if (!notification.hasPromotableCharacteristics()) {
            blocked = true
            cancel()
            return
        }
        manager.notify(ID, notification)
        shown = next
        renewedAt = now
        blocked = false
    }

    private fun cancel() {
        if (shown != null) runCatching { manager.cancel(ID) }
        shown = null
    }

    private fun place(frame: DriveGlance) {
        val window = host.windowManager
        val metrics = host.resources.displayMetrics
        val density = metrics.density
        val next = if (Build.VERSION.SDK_INT >= 30) {
            // Maximum metrics stay in display coordinates while this Activity
            // itself is in picture-in-picture and has a much smaller window.
            val screen = window.maximumWindowMetrics
            val insets = screen.windowInsets
            CapsuleLayout.fit(screen.bounds.width(),density,
                insets.getInsetsIgnoringVisibility(WindowInsets.Type.statusBars()).top,
                insets.displayCutout?.boundingRectTop)
        } else {
            CapsuleLayout.fit(metrics.widthPixels,density,(30*density).roundToInt(),null)
        }
        if (next == null) { hideCapsule(); return }
        val (full,height,gap) = next
        if (layout != next) {
            hideCapsule()
            val strip = LinearLayout(host).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
                background = GradientDrawable().apply {
                    setColor(Color.BLACK)
                    cornerRadius = height*.5f
                }
                for (i in 0..1) {
                    addView(CapsuleValue(host, camera = i == 1), LinearLayout.LayoutParams(0,height,1f).apply {
                        if (i == 0) marginEnd = gap
                    })
                }
                layoutDirection = android.view.View.LAYOUT_DIRECTION_LTR
            }
            val flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
            val params = WindowManager.LayoutParams(full,height,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,flags,PixelFormat.TRANSLUCENT).apply {
                gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                x = next.offset
                y = next.top
                // Keep touch pass-through on Android 12+. Never capture input.
                alpha = if (Build.VERSION.SDK_INT >= 31) min(.79f,
                    host.getSystemService(android.hardware.input.InputManager::class.java).maximumObscuringOpacityForTouch)
                    else 1f
                if (Build.VERSION.SDK_INT >= 30) {
                    layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                    fitInsetsTypes = 0
                }
            }
            window.addView(strip, params)
            capsule = strip
            layout = next
        }
        val strip = capsule ?: return
        (strip.getChildAt(0) as CapsuleValue).text = frame.signal
        (strip.getChildAt(1) as CapsuleValue).text = frame.camera
        strip.contentDescription = listOf(frame.panel.title, frame.panel.detail).joinToString(" ")
        blocked = false
    }

    private fun hideCapsule() {
        capsule?.let { runCatching { host.windowManager.removeViewImmediate(it) } }
        capsule = null
        layout = null
    }

    fun hide() {
        cancel()
        hideCapsule()
    }

    companion object {
        const val CHANNEL = "priocar.status"
        const val ID = 9513
        fun clear(context: Context) {
            runCatching { context.getSystemService(NotificationManager::class.java).cancel(ID) }
        }
    }
}
