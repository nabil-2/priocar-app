package de.nabil.priocar

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.IBinder
import androidx.car.app.notification.CarAppExtender
import androidx.car.app.notification.CarPendingIntent
import androidx.core.app.NotificationCompat

/** Separate from TripService: opening the navigation app must never claim a music session. */
class ProjectionLocation : Service() {
    companion object {
        private const val CHANNEL = "priocar.navigation"
        private const val ID = 9511
        private var wanted = false
        private var current: ProjectionLocation? = null
        private var turn: Pair<String, String>? = null
        private var starting = false
        var denied = false
            private set

        fun enable(ctx: Context) {
            wanted = true
            if (current != null || starting) return
            denied = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) !=
                PackageManager.PERMISSION_GRANTED
            if (denied) return
            try {
                starting = true
                ctx.startForegroundService(Intent(ctx, ProjectionLocation::class.java))
            } catch (_: RuntimeException) {
                // A background start may be refused. Retry when the phone is resumed.
                starting = false
                denied = true
            }
        }

        fun disable(ctx: Context) {
            wanted = false
            turn = null
            starting = false
            current = null
            ctx.stopService(Intent(ctx, ProjectionLocation::class.java))
        }

        fun directions(text: Pair<String, String>?) {
            if (text == turn) return
            turn = text
            current?.let { service ->
                runCatching { service.getSystemService(NotificationManager::class.java).notify(ID, service.notice()) }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        starting = false
        if (!wanted) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        try {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "Android Auto · Navigation", NotificationManager.IMPORTANCE_LOW))
            startForeground(ID, notice())
            current = this
            denied = false
        } catch (_: RuntimeException) {
            denied = true
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun notice(): Notification {
        val open = PendingIntent.getActivity(this, 21, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val info = turn
        val builder = NotificationCompat.Builder(this, CHANNEL)
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setSmallIcon(R.drawable.panel_symbol)
            .setContentTitle(info?.first ?: "PrioCar · Android Auto")
            .setContentText(info?.second ?: "Standort für die Karte im Auto aktiv")
        if (info != null) {
            val launch = CarPendingIntent.getCarApp(this, 22,
                Intent(Intent.ACTION_VIEW).setClass(this, PrioCarService::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT)
            builder.setCategory(NotificationCompat.CATEGORY_NAVIGATION).extend(
                CarAppExtender.Builder().setContentTitle(info.first).setContentText(info.second)
                    .setContentIntent(launch).setImportance(NotificationManager.IMPORTANCE_LOW).build())
        }
        return builder.build()
    }

    override fun onDestroy() {
        if (current === this) current = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
