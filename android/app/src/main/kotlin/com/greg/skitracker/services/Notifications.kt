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
    private const val AUTOSTOP_ID = 7
    private const val STILL_RUNNING_ID = 8
    private const val RATE_ID = 9
    private const val CLIP_ID = 10
    const val BAND_COURSE_ID = 11
    const val EXTRA_CLIP = "clip"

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

    /** Ein Freund hat abrupt angehalten und antwortet nicht. */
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

    /** Ein Freund hat dich gefilmt, der Clip ist angekommen. */
    @SuppressLint("MissingPermission")
    fun clip(context: Context, id: String, name: String?) {
        if (!allowed(context)) return
        val open = PendingIntent.getActivity(
            context, id.hashCode(),
            Intent(context, MainActivity::class.java).setAction(MainActivity.ACTION_OPEN_CLIP).putExtra(EXTRA_CLIP, id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("${name ?: "Jemand"} hat dich gefilmt")
            .setContentText("Tippe hier, um den Clip anzusehen und auszuwerten.")
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        NotificationManagerCompat.from(context).notify(id, CLIP_ID, n)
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

    /** Der Auto-Stopp hat den Tag beendet. Ohne Mitteilung merkt es niemand, der noch weiterfährt (iOS 4.27). */
    fun autoStop(context: Context, reason: com.greg.skitracker.core.power.AutoStopRule.Reason) = simple(context, AUTOSTOP_ID, "Skitag beendet",
        when (reason) {
            com.greg.skitracker.core.power.AutoStopRule.Reason.LEFT_RESORT -> "Du bist nicht mehr im Skigebiet, der Tag ist gespeichert. Fährst du noch weiter? Dann starte ihn neu."
            com.greg.skitracker.core.power.AutoStopRule.Reason.IDLE_IN_AFTERNOON -> "Seit 45 Minuten keine Bewegung, der Tag ist gespeichert. Fährst du noch weiter? Dann starte ihn neu."
            com.greg.skitracker.core.power.AutoStopRule.Reason.FORGOTTEN -> "Seit 4 Stunden keine Bewegung. Der Tag ist gespeichert, die Aufzeichnung ist aus."
        }, high = false)

    /** Der Skitag ist wohl vorbei, aber niemand hat ihn beendet. */
    fun stillRunning(context: Context) = simple(context, STILL_RUNNING_ID, "Dein Skitag läuft noch",
        "Fertig für heute? Öffne Skitracker und beende ihn, das spart Akku.", high = true)

    @SuppressLint("MissingPermission")
    private fun simple(context: Context, id: Int, title: String, text: String, high: Boolean) {
        if (!allowed(context)) return
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setPriority(if (high) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(openApp(context))
            .build()
        NotificationManagerCompat.from(context).notify(id, n)
    }

    fun clearInterrupted(context: Context) = NotificationManagerCompat.from(context).cancel(INTERRUPTED_ID)

    /**
     * „Wie war Piste 11?“ mit fünf Sternen zum Antippen, auch am Sperrbildschirm (iOS 4.83). Knöpfe gäbe es höchstens drei,
     * deshalb eine eigene Ansicht. [silent]: Folgefrage nach der zweiten Piste, ohne noch einmal zu läuten.
     */
    @SuppressLint("MissingPermission")
    fun rate(context: Context, piste: com.greg.skitracker.core.domain.Piste, silent: Boolean) {
        if (!allowed(context)) return
        val title = "Wie war Piste ${piste.ref ?: piste.title}?"
        val starIDs = listOf(R.id.star1, R.id.star2, R.id.star3, R.id.star4, R.id.star5)
        fun view(layout: Int) = android.widget.RemoteViews(context.packageName, layout).apply {
            setTextViewText(R.id.title, title)
            starIDs.forEachIndexed { i, id ->
                val stars = i + 1
                setContentDescription(id, if (stars == 1) "1 Stern" else "$stars Sterne")
                setOnClickPendingIntent(id, PendingIntent.getBroadcast(
                    context, piste.groupKey.hashCode() * 10 + stars,
                    Intent(context, RatePisteReceiver::class.java).putExtra(RatePisteReceiver.PISTE, piste.groupKey).putExtra(RatePisteReceiver.STARS, stars),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ))
            }
        }
        val n = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText("Tippe auf die Sterne.")
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(view(R.layout.notification_rate_small))
            .setCustomBigContentView(view(R.layout.notification_rate))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setSilent(silent)
            .setTimeoutAfter((com.greg.skitracker.core.crew.RatingPrompt.Tuning().validFor * 1000).toLong())
            .setAutoCancel(true)
            .setContentIntent(openApp(context))
            .build()
        NotificationManagerCompat.from(context).notify(RATE_ID, n)
    }

    fun clearRate(context: Context) = NotificationManagerCompat.from(context).cancel(RATE_ID)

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

/** Sterne aus der Mitteilung [Notifications.rate], ohne die App zu öffnen. */
class RatePisteReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val key = intent.getStringExtra(PISTE) ?: return
        val stars = intent.getIntExtra(STARS, 0)
        if (stars !in 1..5) return
        context.container.ratings.rate(key, stars)
        context.container.ratingPrompt.answeredInNotification()
    }

    companion object {
        const val PISTE = "piste"
        const val STARS = "stars"
    }
}

/**
 * Optionaler Auto-Start (Standard aus): Annäherungs-Alarme des Systems an den Talstationen und Drehkreuzen am Berg
 * (`AutoStartRule`, wie iOS 4.15, ohne Play-Dienste). Höchstens einmal am Tag zwischen 7 und 15 Uhr und nicht, wenn es heute
 * schon einen Skitag gibt. Anders als auf iOS startet Android die Aufzeichnung nie selbst aus dem Hintergrund (ein
 * Standort-Vordergrunddienst darf nicht aus dem Hintergrund starten), deshalb fragt die App auch im Modus „automatisch“ per Mitteilung.
 */
object AutoStart {
    private const val MAX_ZONES = 20
    private const val PREFS = "autoStart"
    private const val LAST_TRIGGER = "lastTrigger"
    const val EXTRA_ZONE = "zone"

    private fun pending(context: Context, i: Int, id: String?): PendingIntent = PendingIntent.getBroadcast(
        context, 100 + i, Intent(context, AutoStartReceiver::class.java).apply { if (id != null) putExtra(EXTRA_ZONE, id) },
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
        val zones = c.autoStartZones.take(MAX_ZONES)
        // Bis 4.14 ein Kreis um das ganze Gebiet (Anfragenummer 0): wegräumen.
        runCatching {
            lm.removeProximityAlert(PendingIntent.getBroadcast(context, 0, Intent(context, AutoStartReceiver::class.java), PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
        for (i in 0 until MAX_ZONES) runCatching { lm.removeProximityAlert(pending(context, i, null)) }
        if (!c.settings.automation.value.autoStart || zones.isEmpty() || !hasPermission(context)) return false
        return zones.mapIndexed { i, z ->
            runCatching { lm.addProximityAlert(z.center.latitude, z.center.longitude, z.radius.toFloat(), -1, pending(context, i, z.id)) }.isSuccess
        }.any { it }
    }

    fun lastTrigger(context: Context): Double? =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getLong(LAST_TRIGGER, 0L).takeIf { it > 0 }?.let { it / 1000.0 }

    fun markTriggered(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putLong(LAST_TRIGGER, System.currentTimeMillis()).apply()
}

class AutoStartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!intent.getBooleanExtra(LocationManager.KEY_PROXIMITY_ENTERING, false)) return
        val c = context.container
        if (!c.settings.automation.value.autoStart || c.tracking.isRecording) return
        val lastDay = c.store.allDays().filter { it.mode == com.greg.skitracker.core.tracking.TrackingMode.SKI }.maxOfOrNull { it.startDate }
        val now = System.currentTimeMillis() / 1000.0
        val triggers = com.greg.skitracker.core.power.AutoStartRule().shouldTrigger(now, AutoStart.lastTrigger(context), lastDay)
        c.recordingLog.add("TAG", "Auto-Start: Zone ${intent.getStringExtra(AutoStart.EXTRA_ZONE)}, ${if (triggers) "löst aus" else "heute schon erledigt oder außerhalb der Zeit"}")
        if (!triggers) return
        AutoStart.markTriggered(context)
        Notifications.askToStart(context)
    }
}
