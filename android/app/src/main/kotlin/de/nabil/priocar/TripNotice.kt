package de.nabil.priocar

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.media.session.MediaSession
import android.os.Build
import android.provider.Settings

/**
 * One location notification throughout a trip. A live status can coexist with
 * music. Only explicit media playback associates it with the MediaSession.
 * The player and Android Auto then share exactly the same session and values.
 */
internal class TripNotice(private val service: TripService) {
    private val manager = service.getSystemService(NotificationManager::class.java)
    private val open = openApp(service)
    private val play = action(13, TripService.PLAY, android.R.drawable.ic_media_play, "Medienkarte")
    private val pause = action(14, TripService.PAUSE, android.R.drawable.ic_media_pause, "Pause")
    private val end = action(11, TripService.STOP, android.R.drawable.ic_menu_close_clear_cancel, "Beenden")

    private data class Content(
        val title: String,
        val detail: String,
        val token: MediaSession.Token?,
        val picture: PanelFrame? = null,
    )

    private var foregroundId = STATUS_ID
    private var posted: Content? = null
    private var visible = false
    private var lastChecked = 0L

    private fun content(): Content {
        val frame = PanelHub.latest
        val token = PanelHub.media?.activeToken
        if (token == null && frame != null) {
            val (title, detail) = frame.compact
            return Content(title, detail, null, frame.takeIf { it.hasHint })
        }
        val title = frame?.title ?: "Fahrtanzeige aktiv"
        val detail = when {
            frame == null -> "Warte auf aktuelle Fahrdaten"
            frame.detail.isNotEmpty() -> frame.detail
            frame.queueMetres != null -> ""
            frame.signal == null -> "Derzeit keine Hinweise"
            else -> ""
        }
        return Content(title, detail, token)
    }

    private fun action(id: Int, command: String, icon: Int, label: String): Notification.Action {
        val intent = Intent(service, TripService::class.java).setAction(command)
        val pending = PendingIntent.getService(service, id, intent, PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(Icon.createWithResource(service, icon), label, pending).build()
    }

    private fun base() = Notification.Builder(service, CHANNEL)
        .setSmallIcon(R.drawable.panel_symbol)
        .setColor(0xff2c64b1.toInt())
        .setOngoing(true)
        .setShowWhen(false)
        .setLocalOnly(true)
        .setOnlyAlertOnce(true)
        .setContentIntent(open)
        .apply {
            if (Build.VERSION.SDK_INT >= 31) {
                setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
        }

    private fun build(data: Content, withPicture: Boolean = true): Notification {
        // Keep street names out of the public lock-screen version. The system
        // controls the visibility of the media session separately.
        val builder = base()
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(base().setContentTitle("Fahrtanzeige aktiv").build())
            .setContentTitle(data.title)
        if (data.detail.isNotEmpty()) builder.setContentText(data.detail)
        if (data.token != null) {
            builder.setCategory(Notification.CATEGORY_TRANSPORT)
                .setLargeIcon(Icon.createWithResource(service, R.drawable.launcher))
                .setStyle(Notification.MediaStyle().setMediaSession(data.token)
                    .setShowActionsInCompactView(0, 1))
                .addAction(pause)
        } else {
            builder.setCategory(Notification.CATEGORY_SERVICE)
                .addAction(play)
            val frame = data.picture
            if (withPicture && frame != null) {
                // BigPictureStyle leaves the collapsed template and media
                // controls alone. Keep the payload below 600 KiB on all APIs.
                val style = Notification.BigPictureStyle()
                    .bigPicture(PanelArt.draw(frame, 576, 256))
                if (Build.VERSION.SDK_INT >= 31) {
                    style.showBigPictureWhenCollapsed(false)
                    style.setContentDescription(
                        listOf(frame.title,frame.detail).filter(String::isNotBlank).joinToString(" · "))
                }
                builder.setStyle(style)
            }
        }
        return builder.addAction(end).build()
    }

    fun start() {
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Fahrtanzeige", NotificationManager.IMPORTANCE_LOW)
        )
        val initial = content()
        foregroundId = if (initial.token == null) STATUS_ID else PLAYER_ID
        posted = deliver(foregroundId, initial, true)
        visible = enabled(service)
    }

    // Some OEMs apply tighter binder/bitmap ceilings. Preserve live text
    // and the foreground trip if such a device refuses the picture.
    private fun deliver(id: Int, data: Content, promote: Boolean): Content {
        fun send(picture: Boolean) {
            val n = build(data, picture)
            if (promote) service.startForeground(id, n) else manager.notify(id, n)
        }
        try {
            send(true)
        } catch (e: RuntimeException) {
            if (data.picture == null || e is SecurityException) throw e
            send(false)
        }
        return data
    }

    fun refresh() {
        val next = content()
        // Called for every heartbeat. Do not post duplicates, but handle a
        // delayed permission grant even if the GPS data has not changed.
        if (next == posted) {
            // Avoid querying Android's permission manager at the GPS update rate.
            val now = android.os.SystemClock.elapsedRealtime()
            if (now - lastChecked < 2000L) return
            lastChecked = now
            val wasVisible = visible
            visible = enabled(service)
            if (!visible || wasVisible) return
        }
        try {
            // Android 13 SystemUI can keep filtering the old media entry after
            // Pause, even when getActiveNotifications() reports a normal status.
            // Switching foreground IDs lets Android retire the old notification
            // and place the replacement in the correct part of the shade.
            val id = if (next.token == null) STATUS_ID else PLAYER_ID
            posted = deliver(id, next, id != foregroundId)
            foregroundId = id
        } catch (_: RuntimeException) {
            // A channel or permission can change mid-update. Retry with
            // current values on the next heartbeat, never an old frame.
            posted = null
        }
    }

    companion object {
        private const val CHANNEL = "priocar.location"
        private const val STATUS_ID = 9510
        // The separate navigation service owns 9511.
        private const val PLAYER_ID = 9512

        fun openApp(ctx: Context): PendingIntent = PendingIntent.getActivity(
            ctx, 12, Intent(ctx, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )

        fun enabled(ctx: Context): Boolean {
            val nm = ctx.getSystemService(NotificationManager::class.java)
            return nm.areNotificationsEnabled() &&
                nm.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }

        fun openSettings(activity: Activity): Boolean {
            val nm = activity.getSystemService(NotificationManager::class.java)
            val action = if (nm.areNotificationsEnabled() && nm.getNotificationChannel(CHANNEL) != null)
                Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS else Settings.ACTION_APP_NOTIFICATION_SETTINGS
            return try {
                val settings = Intent(action).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                // Android 16 uses the channel extra even on the app settings intent,
                // hiding the master switch when notifications were denied.
                if (action == Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS) {
                    settings.putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
                }
                activity.startActivity(settings)
                true
            } catch (_: RuntimeException) {
                false
            }
        }
    }
}
