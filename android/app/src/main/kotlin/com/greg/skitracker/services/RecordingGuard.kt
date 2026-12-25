package com.greg.skitracker.services

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.greg.skitracker.app.container

/**
 * Passt auf, dass eine laufende Aufzeichnung nicht unbemerkt abreißt (wie `RecordingGuard.swift`). Manche Handys
 * (z. B. Xiaomi) beenden auch Vordergrunddienste. Solange aufgezeichnet wird, liegt ein Wecker 20 min in der Zukunft,
 * der alle 5 min weiter nach hinten geschoben wird. Läuft die App nicht mehr, schiebt ihn niemand, und es kommt die
 * Mitteilung „Aufzeichnung unterbrochen“. Nie bei Replays.
 */
object RecordingGuard {
    /** Die Mitteilung kommt so lange nach dem letzten Lebenszeichen, ms. */
    const val SILENCE_MS = 20 * 60 * 1000L
    /** So oft wird sie verschoben, ms. */
    const val RENEW_MS = 5 * 60 * 1000L

    @Volatile private var renewed = 0L

    private fun pending(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context, 1, Intent(context, RecordingGuardReceiver::class.java),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /** Lebenszeichen während der Aufzeichnung. */
    @SuppressLint("MissingPermission")
    fun pulse(context: Context, now: Long = System.currentTimeMillis()) {
        if (now - renewed < RENEW_MS) return
        renewed = now
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        runCatching { alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, now + SILENCE_MS, pending(context)) }
    }

    fun end(context: Context) {
        renewed = 0L
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        runCatching { alarms.cancel(pending(context)) }
        Notifications.clearInterrupted(context)
    }
}

class RecordingGuardReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val c = context.container
        // Läuft die Aufzeichnung doch (der Wecker kam zu früh), nur weiterschieben
        if (c.tracking.isRecording) { RecordingGuard.pulse(context); return }
        if (c.settings.source.value.replayFileName != null || c.store.activeDay() == null) return
        Notifications.interrupted(context)
    }
}
