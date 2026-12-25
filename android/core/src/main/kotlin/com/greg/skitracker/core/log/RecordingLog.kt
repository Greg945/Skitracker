package com.greg.skitracker.core.log

import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Ereignis-Protokoll, eine Textdatei pro Tag (wie `RecordingLog.swift`): was die Aufzeichnung wann entschieden hat
 * (GPS-Raten, Höhenquelle, Lücken, Neustarts, Akku). Nur lokal, ohne Positionen.
 *
 * Eine Zeile pro Ereignis: `14:05:12.345 [GPS] …`. Bereiche APP, TAG, GPS, AKKU, HOEHE, STURZ, SYSTEM.
 * [directory] null = nichts schreiben (Tests).
 */
class RecordingLog(val directory: File?, private val zone: ZoneId = ZoneId.systemDefault()) {
    data class LogFile(val file: File) {
        val name: String get() = file.nameWithoutExtension
        val size: Long get() = file.length()
    }

    data class Line(val time: String, val tag: String, val text: String)

    /** Zählt hoch, wenn etwas dazukam (für offene Ansichten). */
    @Volatile var revision = 0
        private set

    private val dayFormat = DateTimeFormatter.ofPattern("yyyy-MM-dd")
    private val timeFormat = DateTimeFormatter.ofPattern("HH:mm:ss.SSS")

    init {
        directory?.mkdirs()
        val limit = LocalDate.now(zone).minusDays(KEEP_DAYS.toLong())
        for (f in files()) runCatching { if (LocalDate.parse(f.name, dayFormat) < limit) f.file.delete() }
    }

    @Synchronized
    fun add(tag: String, text: String, at: Double = System.currentTimeMillis() / 1000.0) {
        val dir = directory ?: return
        val time = Instant.ofEpochMilli((at * 1000).toLong()).atZone(zone)
        val line = "${timeFormat.format(time)} [$tag] ${text.replace('\n', ' ')}\n"
        runCatching { File(dir, dayFormat.format(time) + ".log").appendText(line) }
        revision += 1
    }

    fun files(): List<LogFile> =
        directory?.listFiles { f -> f.extension == "log" }?.map { LogFile(it) }?.sortedByDescending { it.name } ?: emptyList()

    fun file(date: Double): LogFile? {
        val name = dayFormat.format(Instant.ofEpochMilli((date * 1000).toLong()).atZone(zone))
        return files().firstOrNull { it.name == name }
    }

    companion object {
        /** So viele Tage bleiben die Dateien liegen. */
        const val KEEP_DAYS = 60

        fun lines(file: File): List<Line> {
            val text = runCatching { file.readText() }.getOrNull() ?: return emptyList()
            return text.split('\n').filter { it.isNotEmpty() }.map { raw ->
                val parts = raw.split(' ', limit = 3)
                if (parts.size == 3 && parts[1].startsWith("[") && parts[1].endsWith("]")) Line(parts[0], parts[1].drop(1).dropLast(1), parts[2])
                else Line("", "", raw)
            }
        }
    }
}
