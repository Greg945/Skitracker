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

    /**
     * Nur eigene Dateien, die ältesten zuerst; der Name sortiert nach Datum. Die größte bleibt immer (wie iOS 4.17): Nach einem
     * Datenverlust würden sonst drei neue Skitage die letzte vollständige Sicherung verdrängen.
     */
    fun outdated(sizes: Map<String, Long>): List<String> {
        val own = sizes.filterKeys { it.startsWith(PREFIX) && it.endsWith(".json") }
        val largest = own.entries.maxWithOrNull(compareBy<Map.Entry<String, Long>> { it.value }.thenBy { it.key })?.key
        return own.keys.sorted().dropLast(KEEP).filter { it != largest }
    }

    fun needsExport(dayCount: Int, lastExport: Time?, now: Time): Boolean =
        dayCount > 0 && now - (lastExport ?: Double.NEGATIVE_INFINITY) > EXPORT_REMINDER

    /** Schreibt erst vollständig, räumt danach alte Stände weg. Gibt die neue Datei zurück. */
    fun write(text: String, directory: File, now: Time): File {
        directory.mkdirs()
        val target = File(directory, fileName(now))
        val tmp = File(directory, target.name + ".tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(target)) { target.delete(); tmp.renameTo(target) }
        val files = directory.listFiles()?.associate { it.name to it.length() } ?: emptyMap()
        for (old in outdated(files)) File(directory, old).delete()
        return target
    }
}
