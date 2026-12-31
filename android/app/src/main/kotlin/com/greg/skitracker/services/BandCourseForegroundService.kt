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
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.greg.skitracker.R
import com.greg.skitracker.app.MainActivity
import com.greg.skitracker.app.container
import com.greg.skitracker.core.band.BandCourse
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

/** Hält den Snowboard-Kurs auf dem Huawei Band am Laufen, auch bei ausgeschaltetem Bildschirm und ohne Skitag. */
class BandCourseForegroundService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var work: Job? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val service = container.bandCourse
        if (intent?.action == ACTION_STOP) service.setOn(false)
        try {
            ServiceCompat.startForeground(this, Notifications.BAND_COURSE_ID, notification(service.course.state.value), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } catch (e: Exception) {   // Neustart durch das System, während Android das gerade nicht erlaubt
            container.recordingLog.add("BAND", "Kurs am Band: Dienst startet nicht (${e.message ?: e})")
            stopSelf()
            return START_NOT_STICKY
        }
        if (work == null) {
            // Ohne wachen Prozessor bliebe der Text in der Musik-Ansicht aus und damit auch die Tasten
            wakeLock = (getSystemService(POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Skitracker:band").apply { acquire(14 * 60 * 60 * 1000L) }
            work = scope.launch {
                launch {
                    service.course.state.map { it.copy(progress = null) }.distinctUntilChanged().collect { state ->
                        runCatching { NotificationManagerCompat.from(this@BandCourseForegroundService).notify(Notifications.BAND_COURSE_ID, notification(state)) }
                    }
                }.let { updates ->
                    launch(Dispatchers.Default) { service.run() }.join()
                    updates.cancel()
                }
                work = null
                releaseWakeLock()
                ServiceCompat.stopForeground(this@BandCourseForegroundService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_STICKY
    }

    private fun notification(state: BandCourse.State): Notification {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1, Intent(this, BandCourseForegroundService::class.java).setAction(ACTION_STOP), PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, Notifications.CHANNEL_TRACKING)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Übung auf dem Band: ${state.drill.title}")
            .setContentText(when (state.phase) {
                BandCourse.Phase.PROBLEM -> state.problem
                BandCourse.Phase.READY -> "Bereit"
                BandCourse.Phase.PRELOADING -> "Bereit, die nächste Animation lädt"
                else -> "Animation wird geladen"
            })
            .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(open)
            .addAction(0, "Ausschalten", stop)
            .build()
    }

    private fun releaseWakeLock() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    override fun onDestroy() {
        scope.cancel()
        releaseWakeLock()
        super.onDestroy()
    }

    companion object {
        private const val ACTION_STOP = "com.greg.skitracker.bandcourse.STOP"

        fun start(context: Context) {
            runCatching { ContextCompat.startForegroundService(context, Intent(context, BandCourseForegroundService::class.java)) }
        }
    }
}
