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
import com.greg.skitracker.core.tracking.LockScreenPace
import com.greg.skitracker.designsystem.Format
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/**
 * Vordergrunddienst, der die Aufzeichnung am Leben hält (Gegenstück zum Hintergrund-Standort auf iOS).
 * Zeigt eine feste Mitteilung mit Abfahrten und Tiefenmetern und einem „Beenden“-Knopf.
 * Die eigentliche Arbeit macht die `TrackingSession` aus `:core`.
 */
class TrackingForegroundService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var updater: Job? = null
    private var band: Job? = null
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
                // Tempo in der Mitteilung: auf der Piste zügig, im Lift und in der Pause selten (LockScreenPace, wie iOS).
                val pace = LockScreenPace()
                var shown: LockScreenPace.Value? = null
                var shownAt = 0.0
                var stale = false
                while (true) {
                    delay(1_000)
                    val (value, measured) = tracking.paceValue() ?: continue
                    val now = System.currentTimeMillis() / 1000.0
                    val isStale = measured == null || now - measured > STALE_AFTER
                    if (pace.shouldUpdate(shown, value, now - shownAt) || isStale != stale) {
                        shown = value; shownAt = now; stale = isStale
                        androidx.core.app.NotificationManagerCompat.from(this@TrackingForegroundService)
                            .let { nm -> runCatching { nm.notify(NOTIFICATION_ID, notification(tracking.live.value, value, isStale)) } }
                    }
                }
            }
        }
        // Huawei Band als Anzeige: der Schalter wirkt auch mitten im Skitag
        if (band == null) band = scope.launch(Dispatchers.Default) {
            container.settings.source.map { it.bandDisplay }.distinctUntilChanged().collectLatest { on -> if (on) container.bandDisplay.run() }
        }
        return START_STICKY
    }

    private fun notification(live: TrackingSession.Live, pace: LockScreenPace.Value? = null, stale: Boolean = false): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, TrackingForegroundService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val title = when {
            pace == null -> "Skitag läuft"
            stale -> "Kein neuer Wert · Spitze ${pace.maxSpeed} km/h"
            else -> "${pace.speed} km/h · Spitze ${pace.maxSpeed} km/h"
        }
        val activity = when (pace?.activity) { "run" -> "Auf der Piste"; "lift" -> "Im Lift"; "pause" -> "Pause"; else -> null }
        val text = if (live.isRecording || pace != null) {
            listOfNotNull(activity, Format.runs(live.summary.runs.size), Format.altitude(live.skiDescent) + " bergab").joinToString(" · ")
        } else "Aufzeichnung startet …"
        return NotificationCompat.Builder(this, Notifications.CHANNEL_TRACKING)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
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

        /** Ohne neue Messung so lange gilt das Tempo als alt, s (wie iOS). */
        const val STALE_AFTER = 90.0

        fun start(context: Context) {
            ContextCompat.startForegroundService(context, Intent(context, TrackingForegroundService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, TrackingForegroundService::class.java))
        }
    }
}
