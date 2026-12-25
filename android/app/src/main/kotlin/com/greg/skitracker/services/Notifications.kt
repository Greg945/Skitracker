package com.greg.skitracker.services

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.greg.skitracker.R
import com.greg.skitracker.app.MainActivity
import com.greg.skitracker.app.container
import com.greg.skitracker.core.safety.FallDetector
import com.greg.skitracker.designsystem.Format

/** Mitteilungen: Aufzeichnung (still), Hinweise (Sturz, Auto-Start). */
object Notifications {
    const val CHANNEL_TRACKING = "tracking"
    const val CHANNEL_ALERTS = "alerts"
    private const val FALL_ID = 2
    private const val AUTOSTART_ID = 3
    private const val WAYHOME_ID = 4
    private const val FRIEND_FALL_ID = 5
    private const val INTERRUPTED_ID = 6

    fun createChannels(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_TRACKING, context.getString(R.string.channel_tracking), NotificationManager.IMPORTANCE_LOW),
        )
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ALERTS, context.getString(R.string.channel_alerts), NotificationManager.IMPORTANCE_HIGH),
        )
    }

    private fun allowed(context: Context) =
        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun openApp(context: Context, action: String? = null): PendingIntent = PendingIntent.getActivity(
        context, action.hashCode(),
        Intent(context, MainActivity::class.java).setAction(action).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /** „Alles in Ordnung?“ nach einem wahrscheinlichen Sturz (wie `FallNotifier.swift`). */
    @SuppressLint("MissingPermission")
    fun fall(context: Context, alert: FallDetector.Alert) {
        if (!allowed(context)) return
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Alles in Ordnung?")
            .setContentText("Abrupter Halt aus ${Format.speed(alert.speedBefore)}. Tippe, wenn du Hilfe brauchst oder alles gut ist.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setAutoCancel(true)
            .setContentIntent(openApp(context))
            .build()
        NotificationManagerCompat.from(context).notify(FALL_ID, n)
    }

    fun clearFall(context: Context) = NotificationManagerCompat.from(context).cancel(FALL_ID)

    /** Ein Freund aus der Crew hat abrupt angehalten und antwortet nicht. */
    @SuppressLint("MissingPermission")
    fun friendFall(context: Context, name: String, time: Double) {
        if (!allowed(context)) return
        val text = "$name hat um ${Format.time(time)} abrupt angehalten und antwortet nicht. Ruf kurz an."
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("$name antwortet nicht")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setAutoCancel(true)
            .setContentIntent(openApp(context))
            .build()
        NotificationManagerCompat.from(context).notify(FRIEND_FALL_ID + name.hashCode() % 1000, n)
    }

    /** „Zeit für den Heimweg“ (wie iOS, einmal am Tag während der Aufzeichnung). */
    @SuppressLint("MissingPermission")
    fun wayHome(context: Context, title: String, text: String) {
        if (!allowed(context)) return
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(openApp(context))
            .build()
        NotificationManagerCompat.from(context).notify(WAYHOME_ID, n)
    }

    /** Die Aufzeichnung ist abgerissen ([RecordingGuard]). */
    @SuppressLint("MissingPermission")
    fun interrupted(context: Context) {
        if (!allowed(context)) return
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Aufzeichnung unterbrochen")
            .setContentText("Skitracker zeichnet seit etwa 20 Minuten nichts mehr auf. Öffne die App, dann geht dein Skitag weiter.")
            .setStyle(NotificationCompat.BigTextStyle().bigText("Skitracker zeichnet seit etwa 20 Minuten nichts mehr auf. Öffne die App, dann geht dein Skitag weiter."))
            .setAutoCancel(true)
            .setContentIntent(openApp(context))
            .build()
        NotificationManagerCompat.from(context).notify(INTERRUPTED_ID, n)
    }

    fun clearInterrupted(context: Context) = NotificationManagerCompat.from(context).cancel(INTERRUPTED_ID)

    /** Auto-Start: „Skitag starten?“ mit Knopf. */
    @SuppressLint("MissingPermission")
    fun askToStart(context: Context) {
        if (!allowed(context)) return
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Skitag starten?")
            .setContentText("Du bist im Skigebiet. Tippe, um die Aufzeichnung zu starten.")
            .setAutoCancel(true)
            .setContentIntent(openApp(context, MainActivity.ACTION_START_DAY))
            .addAction(0, "Skitag starten", openApp(context, MainActivity.ACTION_START_DAY))
            .build()
        NotificationManagerCompat.from(context).notify(AUTOSTART_ID, n)
    }
}

/**
 * Optionaler Auto-Start (Standard aus): Annäherungs-Alarm des Systems um das Skigebiet (ohne Play-Dienste).
 * Beim Betreten kommt die Mitteilung „Skitag starten?“. Anders als auf iOS startet Android die Aufzeichnung
 * nie selbst aus dem Hintergrund (ein Standort-Vordergrunddienst darf nicht aus dem Hintergrund starten),
 * deshalb fragt die App auch im Modus „automatisch“ per Mitteilung.
 */
object AutoStart {
    private fun pending(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context, 0, Intent(context, AutoStartReceiver::class.java),
        PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun hasPermission(context: Context) =
        ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** Beim App-Start und bei Änderungen der Einstellung. Gibt zurück, ob die Überwachung läuft. */
    @SuppressLint("MissingPermission")
    fun refresh(context: Context): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val c = context.container
        val region = c.region
        runCatching { lm.removeProximityAlert(pending(context)) }
        if (!c.settings.automation.value.autoStart || region == null || !hasPermission(context)) return false
        return runCatching {
            lm.addProximityAlert(region.center.latitude, region.center.longitude, region.radius.toFloat(), -1, pending(context))
        }.isSuccess
    }
}

class AutoStartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!intent.getBooleanExtra(LocationManager.KEY_PROXIMITY_ENTERING, false)) return
        val c = context.container
        if (!c.settings.automation.value.autoStart || c.tracking.isRecording) return
        Notifications.askToStart(context)
    }
}
