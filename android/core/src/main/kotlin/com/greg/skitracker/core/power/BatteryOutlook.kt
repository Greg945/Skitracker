package com.greg.skitracker.core.power

import com.greg.skitracker.core.domain.Time
import java.time.Instant
import java.time.ZoneId
import kotlin.math.floor

/**
 * Wie lange der Akku bei laufender Aufzeichnung noch reicht (wie iOS 4.35): aus dem Verbrauch von heute und dem, was für dieses
 * Akku-Profil an früheren Tagen gemessen wurde. Am Anfang zählt vor allem die Erfahrung.
 */
data class BatteryOutlook(
    /** Verbrauch, % je Stunde. */
    val perHour: Double,
    /** Dann ist nur noch die Reserve übrig, auf 10 min abgerundet. */
    val lastsUntil: Time,
    /** Vor dem Ende des Skitags leer. */
    val isTooShort: Boolean,
) {
    data class Tuning(
        /** Darunter schaltet sich ein Handy in der Kälte manchmal schon ab, und für den Notruf soll etwas bleiben, %. */
        val reserve: Double = 10.0,
        /** So viele Stunden zählen frühere Tage höchstens mit. */
        val learnedHours: Double = 2.0,
        /** Ohne frühere Tage: so lange (h) und so viel (%) muss heute gemessen sein. */
        val minHours: Double = 1.0,
        val minUsed: Double = 3.0,
        /** Weniger ist Messrauschen, % je Stunde. */
        val minPerHour: Double = 1.0,
        /** Bis zu dieser Stunde soll der Akku reichen. */
        val endOfDayHour: Int = 17,
        /** Gewarnt wird erst nach so vielen Stunden heute. */
        val warnAfterHours: Double = 0.5,
    )

    companion object {
        /** [level] 0…1; [used] (%) und [hours] heute mit diesem Profil gemessen. */
        fun make(
            level: Double, used: Double, hours: Double, learned: BatteryStats.Entry?, now: Time,
            zone: ZoneId = ZoneId.systemDefault(), tuning: Tuning = Tuning(),
        ): BatteryOutlook? {
            var allUsed = maxOf(used, 0.0); var allHours = maxOf(hours, 0.0)
            val rate = learned?.perHour
            if (learned != null && rate != null) {
                val weight = minOf(learned.hours, tuning.learnedHours)
                allUsed += rate * weight
                allHours += weight
            } else if (hours < tuning.minHours || used < tuning.minUsed) return null
            if (allHours <= 0) return null
            val perHour = allUsed / allHours
            if (perHour < tuning.minPerHour) return null
            val left = maxOf(level * 100 - tuning.reserve, 0.0) / perHour * 3600
            val until = floor((now + left) / 600) * 600
            val end = Instant.ofEpochSecond(now.toLong()).atZone(zone).toLocalDate().atTime(tuning.endOfDayHour, 0).atZone(zone).toEpochSecond().toDouble()
            return BatteryOutlook(perHour, until, hours >= tuning.warnAfterHours && now < end && until < end)
        }
    }
}
