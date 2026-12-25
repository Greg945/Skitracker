package com.greg.skitracker.core.store

import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.crew.RatingBook
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.fusion.FusedRunCodec
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DayEdits
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.isDownhillRide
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
    /** Name der Rohdatei des Tages (`.skireplay` + `.skimotion`), falls aufgezeichnet. */
    val rawReplayName: String? = null,
    /** Korrekturen von Hand; null = unverändert. Schreiben nur über [DayStore.setEdits]. */
    val edits: DayEdits? = null,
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

    /** Alle Punkte eines Tages in zeitlicher Reihenfolge, Höhe nachträglich geprüft ([VerticalReanalysis]),
     *  ohne das, was von Hand abgeschnitten wurde ([DayEdits]). */
    fun points(day: DayRecord): List<TrackPoint> = analyzer.vertical(trimmedPoints(day)).points

    /** Gespeicherte Punkte ohne das Abgeschnittene. */
    fun trimmedPoints(day: DayRecord): List<TrackPoint> = day.edits?.adjust(storedPoints(day)) ?: storedPoints(day)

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
        val result = analyzer(day.mode).analyze(trimmedPoints(day))
        val stored = runCatching { store(result, day) }.isSuccess
        return if (stored) storedSegments(day(day.id) ?: day) ?: result.segments else result.segments
    }

    /**
     * Nach einem Update mit neuer Erkennung (wie iOS 4.19): veraltete Tage nacheinander neu auswerten, die neuesten zuerst.
     * Sonst rechnet die erste Ansicht alle Tage auf einmal. Gibt die Anzahl zurück. Nicht auf dem Hauptthread aufrufen.
     */
    fun refreshOutdatedDays(): Int {
        var count = 0
        for (id in allDays().filter { !it.isActive && storedSegments(it) == null }.sortedByDescending { it.startDate }.map { it.id }) {
            // Neu holen: In der Zwischenzeit kann der Tag gelöscht oder schon ausgewertet sein.
            val day = day(id) ?: continue
            if (day.isActive || storedSegments(day) != null) continue
            val edits = day.edits
            val result = analyzer(day.mode).analyze(trimmedPoints(day))
            val now = day(id) ?: continue
            if (now.edits != edits || storedSegments(now) != null) continue
            if (runCatching { store(result, now) }.isSuccess) count++
        }
        return count
    }

    /** Zeiträume mit Höhe aus dem GPS (aus der letzten Auswertung). */
    @Synchronized
    fun altitudeSpans(day: DayRecord): List<VerticalReanalysis.Span> {
        val f = File(dir(day.id), ALTITUDE_SPANS)
        if (!f.exists()) return emptyList()
        return runCatching { json.decodeFromString(ListSerializer(VerticalReanalysis.Span.serializer()), f.readText()) }.getOrDefault(emptyList())
    }

    // Fusionierte Abfahrten (`days/<id>/fused/*.bin`, Verzeichnis in `fused.json`)

    @Serializable
    data class FusedRunEntry(val startDate: Time, val endDate: Time, val algorithmVersion: Int, val file: String)

    @Synchronized
    fun fusedEntries(day: DayRecord): List<FusedRunEntry> {
        val f = File(dir(day.id), FUSED_INDEX)
        if (!f.exists()) return emptyList()
        return runCatching { json.decodeFromString(ListSerializer(FusedRunEntry.serializer()), f.readText()) }.getOrDefault(emptyList())
    }

    /** Alle fusionierten Abfahrten des Tages mit dem aktuellen Verfahren, nach Zeit. */
    fun fusedRuns(day: DayRecord): List<FusedRun> =
        fusedEntries(day).filter { it.algorithmVersion == FusedRun.ALGORITHM_VERSION }.sortedBy { it.startDate }
            .mapNotNull { readFused(day, it) }

    /** Die fusionierte Bahn zu einer Abfahrt (überlappt mindestens zur Hälfte), null wenn keine. */
    fun fusedRun(start: Time, end: Time, day: DayRecord): FusedRun? = fusedEntry(start, end, day)?.let { readFused(day, it) }

    fun hasFusedRun(start: Time, end: Time, day: DayRecord): Boolean = fusedEntry(start, end, day) != null

    private fun fusedEntry(start: Time, end: Time, day: DayRecord): FusedRunEntry? {
        val length = maxOf(end - start, 1.0)
        return fusedEntries(day).filter { it.algorithmVersion == FusedRun.ALGORITHM_VERSION }
            .maxByOrNull { overlap(it, start, end) }?.takeIf { overlap(it, start, end) >= 0.5 * length }
    }

    private fun overlap(e: FusedRunEntry, start: Time, end: Time) = maxOf(0.0, minOf(e.endDate, end) - maxOf(e.startDate, start))

    private fun readFused(day: DayRecord, e: FusedRunEntry): FusedRun? =
        File(dir(day.id), "fused/${e.file}").takeIf { it.exists() }?.let { FusedRunCodec.decode(it.readBytes()) }

    /** Speichert eine fusionierte Abfahrt; ersetzt eine ältere derselben Abfahrt. */
    @Synchronized
    fun storeFused(run: FusedRun, start: Time, end: Time, day: DayRecord) =
        storeFusedPayload(FusedRunCodec.encode(run), start, end, run.algorithmVersion, day)

    @Synchronized
    private fun storeFusedPayload(payload: ByteArray, start: Time, end: Time, algorithmVersion: Int, day: DayRecord) {
        val dir = dir(day.id)
        val length = maxOf(end - start, 1.0)
        val (old, keep) = fusedEntries(day).partition { overlap(it, start, end) >= 0.5 * length }
        for (o in old) File(dir, "fused/${o.file}").delete()
        val name = "run-${Math.round(start * 1000)}.bin"
        writeAtomic(File(dir, "fused/$name"), payload)
        val entries = keep.filter { it.file != name } + FusedRunEntry(start, end, algorithmVersion, name)
        writeAtomic(File(dir, FUSED_INDEX), json.encodeToString(ListSerializer(FusedRunEntry.serializer()), entries.sortedBy { it.startDate }).toByteArray())
    }

    @Synchronized
    fun setRawReplayName(day: DayRecord, name: String?): DayRecord {
        val updated = (day(day.id) ?: day).copy(rawReplayName = name)
        save(updated)
        return updated
    }

    /** Auswertung mit den Schwellwerten des Modus (Skitag oder Testmodus Gehen). */
    fun analyzer(mode: TrackingMode): DayAnalyzer = DayAnalyzer(mode.segmentTuning, analyzer.resortFor, analyzer.terrain)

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

    /** Legt einen fertigen Tag an (aus einer Datei). Er gilt nie als laufend, auch wenn die App mittendrin beendet wird. */
    @Synchronized
    fun addFinished(start: Time, engine: TrackingEngine, points: List<TrackPoint>): DayRecord {
        val day = DayRecord(id = UUID.randomUUID().toString().uppercase(), startDate = start, isActive = false, trackingMode = TrackingMode.SKI.raw)
        try {
            save(day)
            return finish(day, engine, points, now = start)
        } catch (e: Exception) {
            delete(day)
            throw e
        }
    }

    /**
     * Schließt einen liegen gebliebenen Tag ab (iOS 4.29/4.30). Seine Werte stehen seit dem letzten Speichern fest und bleiben,
     * auch wenn der Engine-Zustand nicht mehr lesbar ist.
     */
    fun closeLeftover(day: DayRecord, end: Time): DayRecord {
        val updated = (day(day.id) ?: day).copy(isActive = false, endDate = end)
        File(dir(updated.id), ENGINE).delete()
        save(updated)
        return store(analyzer(updated.mode).analyze(storedPoints(updated)), updated)
    }

    /** Speichert Abschnitte und die Zähler für die Liste. */
    @Synchronized
    fun store(result: DayAnalyzer.Result, day: DayRecord): DayRecord {
        val current = day(day.id) ?: day
        var segments = current.edits?.apply(result.segments) ?: result.segments
        if (segments != result.segments) {
            val resort = analyzer.resortFor(result.points)
            if (resort != null) segments = DayAnalyzer.rematch(segments, result.segments, result.points, resort)
        }
        writeAtomic(
            File(dir(current.id), SEGMENTS),
            json.encodeToString(ListSerializer(Segment.serializer()), segments).toByteArray(),
        )
        writeAtomic(
            File(dir(current.id), ALTITUDE_SPANS),
            json.encodeToString(ListSerializer(VerticalReanalysis.Span.serializer()), result.altitudeSpans).toByteArray(),
        )
        val e = result.correctedElevation
        // Das Höchsttempo gehört zu einer Abfahrt, nicht zum Auto oder Skibus davor und danach (wie iOS 4.7).
        val fastestRun = segments.filter { it.kind == SegmentKind.RUN }.maxOfOrNull { it.maxSpeed }
        val fastestOther = segments.filter { it.kind != SegmentKind.RUN }.maxOfOrNull { it.maxSpeed }
        val maxSpeed = if (!current.isActive && current.mode == TrackingMode.SKI && fastestRun != null && fastestOther != null &&
            fastestOther > fastestRun * 1.05) minOf(current.maxSpeed, fastestRun) else current.maxSpeed
        var updated = current.copy(
            maxSpeed = maxSpeed,
            resortID = result.resortID ?: current.resortID,
            ascent = if (e != null && !current.isActive) e.first else current.ascent,
            descent = if (e != null && !current.isActive) e.second else current.descent,
            segmentsVersion = DayAnalyzer.VERSION,
            runCount = segments.count { it.kind == SegmentKind.RUN },
            liftCount = segments.count { it.kind == SegmentKind.LIFT },
        )
        if (!updated.isActive && updated.mode == TrackingMode.SKI) updated = leaveOutRides(segments, updated)
        save(updated)
        return updated
    }

    /**
     * Zu den Tageswerten zählt nur Skifahren (wie iOS 4.16, 4.75): Höhenmeter bergab sind immer die Summe der Abfahrten (ohne Gondel ins Tal
     * und ohne Schieben zum Lift), und Auto oder Skibus gehören auch nicht zu Strecke und Aufstieg. Mehrfach angewendet kommt immer dasselbe heraus.
     */
    private fun leaveOutRides(segments: List<Segment>, day: DayRecord): DayRecord {
        if (segments.isEmpty()) return day
        var d = day.copy(descent = segments.filter { it.kind == SegmentKind.RUN }.sumOf { it.descent })
        if (segments.any { it.kind == SegmentKind.OTHER && it.distance > 500 }) {
            val onMountain = segments.filter { it.kind != SegmentKind.OTHER }
            d = d.copy(distance = minOf(d.distance, onMountain.sumOf { it.distance }), ascent = minOf(d.ascent, onMountain.sumOf { it.ascent }))
        }
        return d
    }

    /** Übernimmt Korrekturen und rechnet den Tag neu. Leere Korrekturen stellen die alten Werte wieder her.
     *  [mode]: Tag außerdem zum Skitag oder zum Test beim Gehen machen (null = lassen). */
    @Synchronized
    fun setEdits(new: DayEdits, day: DayRecord, mode: TrackingMode? = null): DayRecord {
        val stored = day(day.id) ?: day
        val current = if (mode != null) stored.copy(trackingMode = mode.raw) else stored
        val original = current.edits?.original ?: DayEdits.Totals(
            startDate = current.startDate, endDate = current.endDate, distance = current.distance,
            movingTime = current.movingTime, maxSpeed = current.maxSpeed, ascent = current.ascent,
            descent = current.descent, maxAltitude = current.maxAltitude, minAltitude = current.minAltitude,
        )
        val edits = new.copy(original = original)
        val trimmed = edits.adjust(storedPoints(current))
        require(trimmed.size >= 2) { "So bliebe vom Skitag nichts übrig." }
        val analyzer = analyzer(current.mode)
        var totals = original
        if (edits.isTrimmed || edits.usesGpsAltitudeOnly) {
            val new = DayEdits.totals(analyzer.vertical(trimmed).points, analyzer.tuning,
                if (edits.trimEnd == null) original.endDate else null)
            if (new != null) totals = if (edits.isTrimmed) new else original.copy(
                // nur die Höhe ist neu, Strecke und Tempo bleiben
                ascent = new.ascent, descent = new.descent, maxAltitude = new.maxAltitude, minAltitude = new.minAltitude,
            )
        }
        val updated = current.copy(
            edits = if (edits.isEmpty) null else edits,
            startDate = totals.startDate, endDate = totals.endDate, distance = totals.distance,
            movingTime = totals.movingTime, maxSpeed = totals.maxSpeed, ascent = totals.ascent, descent = totals.descent,
            maxAltitude = totals.maxAltitude, minAltitude = totals.minAltitude, pointCount = trimmed.size,
        )
        save(updated)
        val result = analyzer.analyze(trimmed)
        // Korrigierte Höhenmeter nicht über die Werte aus dem Zuschnitt legen
        return store(result.copy(correctedElevation = if (edits.isTrimmed) null else result.correctedElevation), updated)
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
    fun exportBackup(appVersion: String, now: Time, ratings: RatingBook? = null): BackupFile = BackupFile(
        version = BackupFile.CURRENT_VERSION, exportedAt = now, appVersion = appVersion, ratings = ratings,
        days = allDays().filter { !it.isActive }.map { d ->
            BackupFile.Day(
                id = d.id, startDate = d.startDate, endDate = d.endDate, resortID = d.resortID, note = d.note,
                distance = d.distance, movingTime = d.movingTime, maxSpeed = d.maxSpeed, ascent = d.ascent,
                descent = d.descent, maxAltitude = d.maxAltitude, minAltitude = d.minAltitude,
                pointCount = d.pointCount, mode = if (d.mode == TrackingMode.SKI) null else d.trackingMode,
                points = storedPoints(d),
                edits = d.edits?.takeIf { !it.isEmpty },
                fusedRuns = fusedEntries(d).sortedBy { it.startDate }.mapNotNull { e ->
                    File(dir(d.id), "fused/${e.file}").takeIf { it.exists() }?.let {
                        BackupFile.FusedRun(e.startDate, e.endDate, e.algorithmVersion, it.readBytes())
                    }
                },
            )
        },
    )

    /** Tage aus der zuletzt eingespielten Datei, deren Punkte nicht lesbar waren (beschädigt oder aus einer neueren App). */
    @Volatile var unreadableDays: List<Time> = emptyList()
        private set

    /** Liest ein Backup ein. Vorhandene Tage (gleiche ID) werden übersprungen. Gibt die Zahl neuer Tage zurück. */
    fun importBackup(file: BackupFile): Int {
        unreadableDays = emptyList()
        return file.days.count { d ->
            if (day(d.id) != null) return@count false
            // Nicht als leeren Tag anlegen: Er würde später den guten Stand mit derselben ID aussperren (iOS 4.40).
            if (d.points.isEmpty() && d.pointCount > 0) { unreadableDays = unreadableDays + d.startDate; return@count false }
            // Auswerten dauert je Tag Sekunden und läuft ohne Sperre, sonst stünde so lange eine laufende Aufzeichnung (iOS 4.47).
            // Abschnitte werden nicht gesichert, sondern aus den Punkten neu berechnet.
            insert(d, analyzer(TrackingMode.fromRaw(d.mode) ?: TrackingMode.SKI).analyze(d.edits?.adjust(d.points) ?: d.points))
        }
    }

    @Synchronized
    private fun insert(d: BackupFile.Day, analysis: DayAnalyzer.Result): Boolean {
        if (day(d.id) != null) return false   // während des Auswertens dazugekommen
        var day = DayRecord(
            id = d.id.uppercase(), startDate = d.startDate, endDate = d.endDate, isActive = false,
            resortID = d.resortID, note = d.note, distance = d.distance, movingTime = d.movingTime,
            maxSpeed = d.maxSpeed, ascent = d.ascent, descent = d.descent, maxAltitude = d.maxAltitude,
            minAltitude = d.minAltitude, pointCount = d.pointCount,
            trackingMode = (TrackingMode.fromRaw(d.mode) ?: TrackingMode.SKI).raw,
            edits = d.edits?.takeIf { !it.isEmpty },
        )
        val dir = dir(day.id)
        if (d.points.isNotEmpty()) {
            writeAtomic(chunkFile(dir, 0), TrackPointCodec.encode(d.points))
            day = day.copy(chunkCount = 1)
        }
        save(day)
        // Fusionierte Abfahrten mitsichern: Die Rohdaten werden nach einiger Zeit gelöscht.
        for (f in d.fusedRuns) storeFusedPayload(f.payload, f.startDate, f.endDate, f.algorithmVersion, day)
        store(analysis, day)
        return true
    }

    // Intern

    private fun apply(m: TrackingMetrics, day: DayRecord): DayRecord = day.copy(
        distance = m.distance, movingTime = m.movingTime, maxSpeed = m.maxSpeed, ascent = m.ascent,
        descent = m.descent, maxAltitude = m.maxAltitude, minAltitude = m.minAltitude, pointCount = m.pointCount,
        startDate = m.startDate?.let { minOf(day.startDate, it) } ?: day.startDate,
    )

    private fun dir(id: String) = File(daysDir, id.uppercase())

    private fun chunkFile(dir: File, index: Int) = File(dir, "chunk-%05d.bin".format(index))

    internal fun save(day: DayRecord) {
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
        private const val FUSED_INDEX = "fused.json"
    }
}
