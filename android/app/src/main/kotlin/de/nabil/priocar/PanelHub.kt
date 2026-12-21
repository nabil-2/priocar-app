package de.nabil.priocar

import android.app.*
import android.appwidget.*
import android.content.*
import android.os.*
import android.widget.RemoteViews

/** Main-thread publisher. No location history or images are persisted. */
object PanelHub {
    private val main = Handler(Looper.getMainLooper())
    var latest: PanelFrame? = null
        private set
    var media: CarMedia? = null
    var onStop: (() -> Unit)? = null
    private var context: Context? = null
    private val expiry = Runnable { context?.let(::clear) }

    @JvmStatic fun sample(context: Context, data: Map<*, *>) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            main.post { sample(context, data) }
            return
        }
        this.context = context.applicationContext
        main.removeCallbacks(expiry)
        main.postDelayed(expiry, 2200)
        val frame = PanelFrame.read(data)
        if (frame == latest) return
        latest = frame
        PanelWidget.refresh(context)
        media?.changed(frame)
    }

    fun clear(ctx: Context) {
        main.removeCallbacks(expiry)
        latest = null
        media?.clearCard()
        PanelWidget.refresh(ctx)
        context = null
    }
}

class PanelWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        active = true
        ids.forEach { update(context, manager, it) }
    }
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager,
                                           id: Int, options: Bundle) {
        active = true
        update(context, manager, id)
    }
    override fun onDisabled(context: Context) { active = false }
    override fun onEnabled(context: Context) { active = true }

    companion object {
        private var active: Boolean? = null
        fun refresh(ctx: Context) {
            if (active == false) return
            val manager = AppWidgetManager.getInstance(ctx) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(ctx, PanelWidget::class.java))
            active = ids.isNotEmpty()
            ids.forEach { update(ctx, manager, it) }
        }

        private fun update(ctx: Context, manager: AppWidgetManager, id: Int) {
            val options = manager.getAppWidgetOptions(id)
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).coerceAtLeast(120)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).coerceAtLeast(80)
            val ratio = (width.toFloat() / height).coerceIn(.85f, 3.2f)
            val w = (width * 2).coerceIn(360, 640)
            val frame = PanelHub.latest ?: PanelFrame()
            val views = RemoteViews(ctx.packageName, R.layout.panel_widget)
            views.setImageViewBitmap(R.id.panel_art, PanelArt.draw(frame, w, (w/ratio).toInt().coerceAtMost(540)))
            views.setContentDescription(R.id.panel_art, listOf(frame.title,frame.detail).joinToString(" "))
            val open = PendingIntent.getActivity(ctx, 40, Intent(ctx, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.panel_art, open)
            try {
                manager.updateAppWidget(id, views)
            } catch (_: IllegalArgumentException) {
                // Older hosts can impose a smaller bitmap budget.
                views.setImageViewBitmap(R.id.panel_art, PanelArt.draw(frame, 280, (280/ratio).toInt()))
                runCatching { manager.updateAppWidget(id, views) }
            }
        }
    }
}

/** A trip can only be started from the visible phone activity. */
class TripService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { finishTrip() }
    private var running = false
    private var pendingNotice: Notification? = null
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != START || !requested) {
            finishTrip()
            return START_NOT_STICKY
        }
        val channel = "priocar.location"
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(channel, "Fahrtanzeige", NotificationManager.IMPORTANCE_LOW))
        val stop = PendingIntent.getService(this, 11, Intent(this, TripService::class.java)
            .setAction(STOP), PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(this, 12, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE)
        val notice = Notification.Builder(this, channel)
            .setSmallIcon(R.drawable.panel_symbol).setOngoing(true).setOnlyAlertOnce(true)
            .setContentTitle("PrioCar · Fahrtanzeige")
            .setContentText("Standort für die Fahrtanzeige aktiv")
            .setContentIntent(open).setShowWhen(false)
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_pause, "Beenden", stop).build())
            .build()
        try {
            pendingNotice = notice.takeUnless { nm.areNotificationsEnabled() }
            startForeground(9510, notice)
            running = true
            current = this
            heartbeat()
            startService(Intent(this, CarMedia::class.java))
        } catch (_: RuntimeException) {
            finishTrip()
        }
        return START_NOT_STICKY
    }

    private fun heartbeat() {
        // The user can grant notifications after the first startForeground.
        // Android does not automatically repost an initially hidden notice.
        pendingNotice?.let { notice ->
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.areNotificationsEnabled()) {
                nm.notify(9510, notice)
                pendingNotice = null
            }
        }
        handler.removeCallbacks(timeout)
        handler.postDelayed(timeout, 15000L)
    }

    private fun finishTrip() {
        requested = false
        current = null
        handler.removeCallbacks(timeout)
        PanelHub.clear(this)
        stopService(Intent(this, CarMedia::class.java))
        if (running) stopForeground(STOP_FOREGROUND_REMOVE)
        running = false
        pendingNotice = null
        PanelHub.onStop?.invoke()
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) = finishTrip()
    override fun onDestroy() {
        if (running) finishTrip()
        super.onDestroy()
    }

    companion object {
        private const val START = "priocar.startTrip"
        private const val STOP = "priocar.endTrip"
        private var current: TripService? = null
        var requested = false
            private set
        fun enable(activity: Activity): Boolean {
            if (activity.isFinishing || activity.isDestroyed ||
                activity.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) !=
                android.content.pm.PackageManager.PERMISSION_GRANTED) return false
            return try {
                requested = true
                activity.startForegroundService(Intent(activity, TripService::class.java).setAction(START))
                true
            } catch (_: RuntimeException) {
                requested = false
                false
            }
        }
        fun disable(ctx: Context) {
            requested = false
            if (current != null) current?.finishTrip() else {
                ctx.stopService(Intent(ctx, TripService::class.java))
                PanelHub.clear(ctx)
            }
        }
        fun publish(ctx: Context, data: Map<*, *>) {
            if (!requested) return
            current?.heartbeat()
            PanelHub.sample(ctx, data)
        }
    }
}
