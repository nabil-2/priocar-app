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
    internal var onDisplay: ((Map<*, *>?, PanelFrame?) -> Unit)? = null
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
        onDisplay?.invoke(data, frame)
        if (frame != latest) {
            latest = frame
            PanelWidget.refresh(context)
            media?.changed(frame)
        }
        TripService.refreshNotice()
    }

    fun clear(ctx: Context) {
        main.removeCallbacks(expiry)
        latest = null
        onDisplay?.invoke(null, null)
        media?.clearCard()
        PanelWidget.refresh(ctx)
        TripService.refreshNotice()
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
    private val notice by lazy { TripNotice(this) }
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // A notification action is only valid for a trip already in progress.
        // Tapping a stale action after stopping cannot start location access.
        if (!requested) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        when (intent?.action) {
            PLAY -> if (running) PanelHub.media?.play()
            PAUSE -> if (running) PanelHub.media?.clearCard()
            STOP -> finishTrip()
            START -> startTrip()
        }
        return START_NOT_STICKY
    }

    private fun startTrip() {
        try {
            notice.start()
            running = true
            current = this
            heartbeat()
            startService(Intent(this, CarMedia::class.java))
        } catch (_: RuntimeException) {
            finishTrip()
        }
    }

    private fun heartbeat() {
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
        internal const val STOP = "priocar.endTrip"
        internal const val PLAY = "priocar.playCard"
        internal const val PAUSE = "priocar.pauseCard"
        private var current: TripService? = null
        val started: Boolean get() = requested && current?.running == true
        var requested = false
            private set
        internal fun refreshNotice() {
            if (requested) current?.notice?.refresh()
        }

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
