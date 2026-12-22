package com.greg.skitracker.core.store

import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackPointCodec
import com.greg.skitracker.core.tracking.TrackingEngine
import com.greg.skitracker.core.tracking.TrackingMetrics
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.VerticalReanalysis
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File
import java.util.UUID

/**
 * Ein gespeicherter Skitag (Gegenstück zu `SkiDayRecord` auf iOS). Unveränderlich; Änderungen über [DayStore].
 * Die Punkte liegen getrennt in Binärblöcken ([TrackPointCodec]), die Abschnitte als JSON-Zwischenspeicher.
 */
@Serializable
data class DayRecord(
    /** UUID in Großbuchstaben (wie iOS, damit Backups dieselben IDs behalten). */
    val id: String,
    val startDate: Time,
    val endDate: Time? = null,
    /** true, solange die Aufzeichnung läuft (auch nach einem Neustart der App). */
    val isActive: Boolean = true,
    val resortID: String? = null,
    val note: String? = null,
    val distance: Double = 0.0,
    val movingTime: Double = 0.0,
    val maxSpeed: Double = 0.0,
    val ascent: Double = 0.0,
    val descent: Double = 0.0,
    val maxAltitude: Double? = null,
    val minAltitude: Double? = null,
    val pointCount: Int = 0,
    val runCount: Int = 0,
    val liftCount: Int = 0,
    /** Abschnitte gelten nur, wenn das gleich `DayAnalyzer.VERSION` ist. */
    val segmentsVersion: Int = 0,
    /** `TrackingMode.raw`: „ski“ oder „walkingTest“. */
    val trackingMode: String = TrackingMode.SKI.raw,
    /** Anzahl der Punkt-Blöcke auf der Platte. */
    val chunkCount: Int = 0,
) {
    val mode: TrackingMode get() = TrackingMode.fromRaw(trackingMode) ?: TrackingMode.SKI
}

/**
 * Einziger Zugang zu gespeicherten Skitagen (wie `DayRepository` auf iOS), als Dateien:
 * `days/<id>/day.json`, `chunk-00000.bin` …, `segments.json`, `engine.json`.
 * Jede Datei wird atomar geschrieben (erst temporär, dann umbenannt), damit ein Absturz nichts zerstört.
 */
class DayStore(val root: File, var analyzer: DayAnalyzer = DayAnalyzer()) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = false }
    private val daysDir = File(root, "days")
    private val _days = MutableStateFlow<List<DayRecord>>(emptyList())

    /** Alle Tage, neueste zuerst. */
    val days: StateFlow<List<DayRecord>> = _days.asStateFlow()

    init {
        daysDir.mkdirs()
        _days.value = loadAll()
    }

    // Lesen

    fun allDays(): List<DayRecord> = _days.value

    fun activeDay(): DayRecord? = _days.value.firstOrNull { it.isActive }

    fun day(id: String): DayRecord? = _days.value.firstOrNull { it.id.equals(id, ignoreCase = true) }

    /** Alle Punkte eines Tages in zeitlicher Reihenfolge, Höhe nachträglich geprüft ([VerticalReanalysis]). */
    fun points(day: DayRecord): List<TrackPoint> = VerticalReanalysis.analyze(storedPoints(day)).points

    /** Punkte so, wie sie gespeichert sind (Backup). */
    @Synchronized
    fun storedPoints(day: DayRecord): List<TrackPoint> {
        val dir = dir(day.id)
        val out = ArrayList<TrackPoint>(day.pointCount)
        for (i in 0 until day.chunkCount) {
            val f = chunkFile(dir, i)
            if (f.exists()) out += TrackPointCodec.decode(f.readBytes())
        }
        return out
    }

    /** Gespeicherte Abschnitte, falls sie zur aktuellen Erkennung passen. */
    @Synchronized
    fun storedSegments(day: DayRecord): List<Segment>? {
        if (day.segmentsVersion != DayAnalyzer.VERSION) return null
        val f = File(dir(day.id), SEGMENTS)
        if (!f.exists()) return null
        return runCatching { json.decodeFromString(ListSerializer(Segment.serializer()), f.readText()) }.getOrNull()
    }

    /** Abschnitte eines Tages; berechnet und speichert sie neu, wenn sie fehlen oder veraltet sind. */
    fun segments(day: DayRecord): List<Segment> {
        storedSegments(day)?.let { return it }
        val result = analyzer(day.mode).analyze(storedPoints(day))
        runCatching { store(result, day) }
        return result.segments
    }

    /** Zeiträume mit Höhe aus dem GPS (aus der letzten Auswertung). */
    @Synchronized
    fun altitudeSpans(day: DayRecord): List<VerticalReanalysis.Span> {
        val f = File(dir(day.id), ALTITUDE_SPANS)
        if (!f.exists()) return emptyList()
        return runCatching { json.decodeFromString(ListSerializer(VerticalReanalysis.Span.serializer()), f.readText()) }.getOrDefault(emptyList())
    }

    /** Auswertung mit den Schwellwerten des Modus (Skitag oder Testmodus Gehen). */
    fun analyzer(mode: TrackingMode): DayAnalyzer = DayAnalyzer(mode.segmentTuning, analyzer.resortFor)

    @Synchronized
    fun engine(day: DayRecord): TrackingEngine? {
        val f = File(dir(day.id), ENGINE)
        if (!f.exists()) return null
        return runCatching { json.decodeFromString(TrackingEngine.serializer(), f.readText()) }.getOrNull()
    }

    // Schreiben

    @Synchronized
    fun startDay(at: Time, resortID: String? = null, mode: TrackingMode = TrackingMode.SKI): DayRecord {
        val day = DayRecord(
            id = UUID.randomUUID().toString().uppercase(), startDate = at, resortID = resortID,
            trackingMode = mode.raw,
        )
        save(day)
        return day
    }

    /** Speichert neue Punkte als Block und den aktuellen Engine-Zustand. */
    @Synchronized
    fun append(points: List<TrackPoint>, engine: TrackingEngine, day: DayRecord): DayRecord {
        val current = day(day.id) ?: day
        val dir = dir(current.id)
        var updated = current
        if (points.isNotEmpty()) {
            writeAtomic(chunkFile(dir, current.chunkCount), TrackPointCodec.encode(points))
            updated = updated.copy(chunkCount = current.chunkCount + 1)
        }
        updated = apply(engine.metrics, updated)
        writeAtomic(File(dir, ENGINE), json.encodeToString(TrackingEngine.serializer(), engine).toByteArray())
        save(updated)
        return updated
    }

    @Synchronized
    fun finish(day: DayRecord, engine: TrackingEngine, remaining: List<TrackPoint>, now: Time): DayRecord {
        var updated = append(remaining, engine, day)
        updated = updated.copy(isActive = false, endDate = engine.metrics.lastDate ?: now)
        File(dir(updated.id), ENGINE).delete()   // nicht mehr nötig, spart Platz
        save(updated)
        return store(analyzer(updated.mode).analyze(storedPoints(updated)), updated)
    }

    /** Speichert Abschnitte und die Zähler für die Liste. */
    @Synchronized
    fun store(result: DayAnalyzer.Result, day: DayRecord): DayRecord {
        val current = day(day.id) ?: day
        val segments = result.segments
        writeAtomic(
            File(dir(current.id), SEGMENTS),
            json.encodeToString(ListSerializer(Segment.serializer()), segments).toByteArray(),
        )
        writeAtomic(
            File(dir(current.id), ALTITUDE_SPANS),
            json.encodeToString(ListSerializer(VerticalReanalysis.Span.serializer()), result.altitudeSpans).toByteArray(),
        )
        val e = result.correctedElevation
        val updated = current.copy(
            resortID = result.resortID ?: current.resortID,
            ascent = if (e != null && !current.isActive) e.first else current.ascent,
            descent = if (e != null && !current.isActive) e.second else current.descent,
            segmentsVersion = DayAnalyzer.VERSION,
            runCount = segments.count { it.kind == SegmentKind.RUN },
            liftCount = segments.count { it.kind == SegmentKind.LIFT },
        )
        save(updated)
        return updated
    }

    @Synchronized
    fun setNote(day: DayRecord, note: String?): DayRecord {
        val updated = (day(day.id) ?: day).copy(note = note?.takeIf { it.isNotBlank() })
        save(updated)
        return updated
    }

    @Synchronized
    fun delete(day: DayRecord) {
        dir(day.id).deleteRecursively()
        _days.value = _days.value.filterNot { it.id == day.id }
    }

    // Backup

    /** Alle abgeschlossenen Tage als Backup (gleiches Format wie iOS). */
    fun exportBackup(appVersion: String, now: Time): BackupFile = BackupFile(
        version = BackupFile.CURRENT_VERSION, exportedAt = now, appVersion = appVersion,
        days = allDays().filter { !it.isActive }.map { d ->
            BackupFile.Day(
                id = d.id, startDate = d.startDate, endDate = d.endDate, resortID = d.resortID, note = d.note,
                distance = d.distance, movingTime = d.movingTime, maxSpeed = d.maxSpeed, ascent = d.ascent,
                descent = d.descent, maxAltitude = d.maxAltitude, minAltitude = d.minAltitude,
                pointCount = d.pointCount, mode = if (d.mode == TrackingMode.SKI) null else d.trackingMode,
                points = storedPoints(d),
            )
        },
    )

    /** Liest ein Backup ein. Vorhandene Tage (gleiche ID) werden übersprungen. Gibt die Zahl neuer Tage zurück. */
    @Synchronized
    fun importBackup(file: BackupFile): Int {
        var imported = 0
        for (d in file.days) {
            if (day(d.id) != null) continue
            var day = DayRecord(
                id = d.id.uppercase(), startDate = d.startDate, endDate = d.endDate, isActive = false,
                resortID = d.resortID, note = d.note, distance = d.distance, movingTime = d.movingTime,
                maxSpeed = d.maxSpeed, ascent = d.ascent, descent = d.descent, maxAltitude = d.maxAltitude,
                minAltitude = d.minAltitude, pointCount = d.pointCount,
                trackingMode = (TrackingMode.fromRaw(d.mode) ?: TrackingMode.SKI).raw,
            )
            val dir = dir(day.id)
            if (d.points.isNotEmpty()) {
                writeAtomic(chunkFile(dir, 0), TrackPointCodec.encode(d.points))
                day = day.copy(chunkCount = 1)
            }
            save(day)
            // Abschnitte werden nicht gesichert, sondern aus den Punkten neu berechnet.
            store(analyzer(day.mode).analyze(d.points), day)
            imported++
        }
        return imported
    }

    // Intern

    private fun apply(m: TrackingMetrics, day: DayRecord): DayRecord = day.copy(
        distance = m.distance, movingTime = m.movingTime, maxSpeed = m.maxSpeed, ascent = m.ascent,
        descent = m.descent, maxAltitude = m.maxAltitude, minAltitude = m.minAltitude, pointCount = m.pointCount,
        startDate = m.startDate?.let { minOf(day.startDate, it) } ?: day.startDate,
    )

    private fun dir(id: String) = File(daysDir, id.uppercase())

    private fun chunkFile(dir: File, index: Int) = File(dir, "chunk-%05d.bin".format(index))

    private fun save(day: DayRecord) {
        val dir = dir(day.id)
        dir.mkdirs()
        writeAtomic(File(dir, DAY), json.encodeToString(DayRecord.serializer(), day).toByteArray())
        val others = _days.value.filterNot { it.id == day.id }
        _days.value = (others + day).sortedByDescending { it.startDate }
    }

    private fun loadAll(): List<DayRecord> =
        (daysDir.listFiles() ?: emptyArray()).filter { it.isDirectory }.mapNotNull { dir ->
            val f = File(dir, DAY)
            if (!f.exists()) null
            else runCatching { json.decodeFromString(DayRecord.serializer(), f.readText()) }.getOrNull()
        }.sortedByDescending { it.startDate }

    private fun writeAtomic(target: File, bytes: ByteArray) {
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, target.name + ".tmp")
        tmp.writeBytes(bytes)
        if (!tmp.renameTo(target)) {
            target.delete()
            if (!tmp.renameTo(target)) error("Konnte ${target.name} nicht speichern")
        }
    }

    companion object {
        private const val DAY = "day.json"
        private const val SEGMENTS = "segments.json"
        private const val ALTITUDE_SPANS = "altitude-spans.json"
        private const val ENGINE = "engine.json"
    }
}
