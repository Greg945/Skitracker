package com.greg.skitracker.core.backup

import com.greg.skitracker.core.domain.Time
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Sichert nach jedem Skitag von selbst und behält die letzten Stände (wie `AutoBackupService.swift`).
 * Schützt vor Verlust in der App; gegen ein verlorenes Handy hilft nur eine Kopie woanders.
 */
object AutoBackup {
    /** So viele Stände bleiben liegen. */
    const val KEEP = 3
    /** Danach erinnern die Einstellungen an eine Kopie außerhalb des Handys, s. */
    const val EXPORT_REMINDER = 14 * 24 * 3600.0
    const val PREFIX = "Skitracker-Auto-"

    private val format = DateTimeFormatter.ofPattern("yyyy-MM-dd-HHmm")

    fun fileName(t: Time, zone: ZoneId = ZoneId.systemDefault()): String =
        PREFIX + format.format(Instant.ofEpochSecond(t.toLong()).atZone(zone)) + ".json"

    /** Nur eigene Dateien, die ältesten zuerst; der Name sortiert nach Datum. */
    fun outdated(names: List<String>): List<String> =
        names.filter { it.startsWith(PREFIX) && it.endsWith(".json") }.sorted().dropLast(KEEP)

    fun needsExport(dayCount: Int, lastExport: Time?, now: Time): Boolean =
        dayCount > 0 && now - (lastExport ?: Double.NEGATIVE_INFINITY) > EXPORT_REMINDER

    /** Schreibt erst vollständig, räumt danach alte Stände weg. Gibt die neue Datei zurück. */
    fun write(text: String, directory: File, now: Time): File {
        directory.mkdirs()
        val target = File(directory, fileName(now))
        val tmp = File(directory, target.name + ".tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(target)) { target.delete(); tmp.renameTo(target) }
        for (old in outdated(directory.list()?.toList() ?: emptyList())) File(directory, old).delete()
        return target
    }
}
