package com.greg.skitracker.services

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.greg.skitracker.R
import com.greg.skitracker.app.MainActivity
import com.greg.skitracker.app.container
import com.greg.skitracker.core.session.TrackingSession
import com.greg.skitracker.designsystem.Format
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Vordergrunddienst, der die Aufzeichnung am Leben hält (Gegenstück zum Hintergrund-Standort auf iOS).
 * Zeigt eine feste Mitteilung mit Abfahrten und Tiefenmetern und einem „Beenden“-Knopf.
 * Die eigentliche Arbeit macht die `TrackingSession` aus `:core`.
 */
class TrackingForegroundService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var updater: Job? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val tracking = container.tracking
        if (intent?.action == ACTION_STOP) {
            tracking.stop()   // ruft onStopped → stopSelf
            stopSelfCleanly()
            return START_NOT_STICKY
        }
        ServiceCompat.startForeground(
            this, NOTIFICATION_ID, notification(tracking.live.value),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
        )
        // Bewegungssensoren liefern im Hintergrund nur mit wachem Prozessor gleichmäßig (25 Hz).
        if (wakeLock == null) {
            wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Skitracker:tracking")
                .apply { acquire(14 * 60 * 60 * 1000L) }
        }
        scope.launch(Dispatchers.Default) {
            if (container.store.activeDay() != null) tracking.restoreIfNeeded() else tracking.start()
            if (!tracking.isRecording) launch(Dispatchers.Main) { stopSelfCleanly() }
        }
        if (updater == null) {
            updater = scope.launch {
                // Mitteilung höchstens alle 5 s auffrischen (Akku).
                while (true) {
                    delay(5_000)
                    val live = tracking.live.value
                    if (live.isRecording) {
                        androidx.core.app.NotificationManagerCompat.from(this@TrackingForegroundService)
                            .let { nm -> runCatching { nm.notify(NOTIFICATION_ID, notification(live)) } }
                    }
                }
            }
        }
        return START_STICKY
    }

    private fun notification(live: TrackingSession.Live): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, TrackingForegroundService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val runs = live.summary.runs.size
        val text = if (live.isRecording) {
            "$runs Abfahrten · ${Format.altitude(live.metrics.descent)} Tiefenmeter · ${Format.distance(live.metrics.distance)}"
        } else "Aufzeichnung startet …"
        return NotificationCompat.Builder(this, Notifications.CHANNEL_TRACKING)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Skitag läuft")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .addAction(0, "Beenden", stop)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    private fun stopSelfCleanly() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        updater?.cancel()
        scope.cancel()
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        // Speichern, falls das System den Dienst beendet; die Aufzeichnung läuft beim nächsten Start weiter.
        container.tracking.flush()
        super.onDestroy()
    }

    companion object {
        const val NOTIFICATION_ID = 1
        const val ACTION_STOP = "com.greg.skitracker.tracking.STOP"

        fun start(context: Context) {
            ContextCompat.startForegroundService(context, Intent(context, TrackingForegroundService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, TrackingForegroundService::class.java))
        }
    }
}
