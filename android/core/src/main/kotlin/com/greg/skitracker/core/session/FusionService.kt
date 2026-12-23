package com.greg.skitracker.core.session

import com.greg.skitracker.core.analysis.TurnTuning
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.fusion.FusionEngine
import com.greg.skitracker.core.fusion.FusionInput
import com.greg.skitracker.core.fusion.FusionTuning
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.replay.RawSensorRecorder
import com.greg.skitracker.core.replay.ReplayParser
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.store.DayStore
import com.greg.skitracker.core.tracking.Segment
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Rechnet die Fusion je Abfahrt im Hintergrund und speichert das Ergebnis (wie `FusionService.swift`).
 * Auslöser (`SensorPlan.FusionTiming`): nach jeder Abfahrt im Lift ([TrackingSession]), am Tagesende, beim Laden
 * oder von Hand. Nie, wenn das Handy zu warm ist ([canRun]).
 */
class FusionService(private val store: DayStore, private val directory: File?, private val scope: CoroutineScope) {
    /** Woher die Rohdaten kommen. */
    sealed class Source {
        data class Memory(
            val locations: List<LocationReading>, val altitudes: List<AltitudeReading>,
            val batches: List<ImuBatch>, val imuFiles: List<File>,
        ) : Source()

        data class Files(val files: List<File>) : Source()
    }

    data class Status(val isRunning: Boolean = false, val lastMessage: String? = null, val revision: Int = 0)

    private val _status = MutableStateFlow(Status())
    val status: StateFlow<Status> = _status.asStateFlow()

    var tuning: () -> FusionTuning = { FusionTuning.standard }
    /** Schalter „Barometer benutzen“; aus = Höhe der Bahn nur aus GPS und Geländemodell. */
    @Volatile var usesBarometer: () -> Boolean = { true }
    var turnTuning: () -> TurnTuning = { TurnTuning.standard }
    /** Je gerechneter Abfahrt mit der Rechenzeit (s), für die Akku-Statistik. */
    var onComputed: ((Double) -> Unit)? = null
    /** Je gespeicherter Abfahrt (Tag-ID, Ergebnis). */
    var onFused: ((String, FusedRun) -> Unit)? = null
    /** Höhenmodell zum Skigebiet eines Tages, null = keins. */
    var terrainFor: (String?) -> ElevationModel? = { null }
    /** false = Handy zu warm. */
    var canRun: () -> Boolean = { true }

    private val queue = Channel<suspend () -> Unit>(Channel.UNLIMITED)

    init {
        scope.launch { for (job in queue) runCatching { job() } }
    }

    /** Nach einer Abfahrt (live): nur diese eine. */
    fun fuseRun(start: Time, end: Time, dayID: String, source: Source) {
        queue.trySend {
            val day = store.day(dayID) ?: return@trySend
            compute(listOf(start to end), day, source)
        }
    }

    /** Alle (oder nur noch fehlende) Abfahrten eines Tages, in der Warteschlange. */
    fun enqueueDay(day: DayRecord, onlyMissing: Boolean = true, source: Source? = null) {
        queue.trySend { fuseDay(day, onlyMissing, source) }
    }

    suspend fun fuseDay(day: DayRecord, onlyMissing: Boolean = true, source: Source? = null): Int {
        val current = store.day(day.id) ?: day
        val runs = withContext(Dispatchers.Default) { store.segments(current) }.filter { it.kind == SegmentKind.RUN }
            .filter { !onlyMissing || !store.hasFusedRun(it.start, it.end, current) }
            .map { it.start to it.end }
        if (runs.isEmpty()) return 0
        return compute(runs, current, source ?: Source.Files(rawFiles(current)))
    }

    /** Von Hand eine Abfahrt neu rechnen. */
    suspend fun fuse(segment: Segment, day: DayRecord): Boolean =
        compute(listOf(segment.start to segment.end), day, Source.Files(rawFiles(day)), force = true) > 0

    /** Entwickler: beide Lage-Varianten rechnen (A = Lagesensor, B = Gyroskop), ohne zu speichern. */
    suspend fun compareVariants(segment: Segment, day: DayRecord): Pair<FusedRun, FusedRun>? {
        setRunning(true)
        try {
            val source = Source.Files(rawFiles(day))
            val runs = listOf(segment.start to segment.end)
            val terrain = terrainFor(day.resortID)
            val turns = turnTuning()
            return withContext(Dispatchers.Default) {
                val a = fuse(runs, source, tuning().copy(attitudeSource = FusionTuning.AttitudeSource.APPLE), turns, terrain, usesBarometer()).firstOrNull()?.third
                val b = fuse(runs, source, tuning().copy(attitudeSource = FusionTuning.AttitudeSource.GYRO), turns, terrain, usesBarometer()).firstOrNull()?.third
                if (a != null && b != null) a to b else null
            }
        } finally {
            setRunning(false)
        }
    }

    /** Beim Laden: fehlende Abfahrten der letzten Tage nachholen. */
    fun fusePendingWhileCharging(days: List<DayRecord>) {
        for (day in days) if (!day.isActive && rawFiles(day).isNotEmpty()) queue.trySend { if (canRun()) fuseDay(day) }
    }

    /** Ob es für den Tag Rohdaten mit IMU gibt. */
    fun hasRawData(day: DayRecord): Boolean = rawFiles(day).any { imuFile(it).exists() }

    private fun setRunning(v: Boolean) { _status.value = _status.value.copy(isRunning = v) }

    private suspend fun compute(runs: List<Pair<Time, Time>>, day: DayRecord, source: Source, force: Boolean = false): Int {
        if (!canRun() && !force) {
            _status.value = _status.value.copy(lastMessage = "Handy zu warm, Fusion später")
            return 0
        }
        setRunning(true)
        try {
            val tuning = tuning()
            val turns = turnTuning()
            val terrain = terrainFor(day.resortID)
            val baro = usesBarometer()
            val started = System.nanoTime()
            val results = withContext(Dispatchers.Default) { fuse(runs, source, tuning, turns, terrain, baro) }
            var stored = 0
            for ((start, end, run) in results) {
                run ?: continue
                runCatching { store.storeFused(run, start, end, day) }
                    .onSuccess { stored++; onFused?.invoke(day.id, run) }
                    .onFailure { _status.value = _status.value.copy(lastMessage = it.message) }
            }
            val perRun = (System.nanoTime() - started) / 1e9 / maxOf(results.size, 1)
            repeat(results.size) { onComputed?.invoke(perRun) }
            val s = _status.value
            _status.value = when {
                stored > 0 -> s.copy(revision = s.revision + 1, lastMessage = "$stored Abfahrten fusioniert")
                results.all { it.third == null } -> s.copy(lastMessage = "Keine Rohdaten für die Fusion")
                else -> s
            }
            return stored
        } finally {
            setRunning(false)
        }
    }

    /** Rohdateien eines Tages: laut Tag gespeichert und alle, die in seinem Zeitraum begonnen haben. */
    fun rawFiles(day: DayRecord): List<File> {
        val files = directory?.listFiles() ?: return emptyList()
        val start = day.startDate - 120
        val end = (day.endDate ?: (System.currentTimeMillis() / 1000.0)) + 60
        return files.filter { f ->
            if (f.extension != RawSensorRecorder.FILE_EXTENSION) return@filter false
            if (f.name == day.rawReplayName) return@filter true
            val date = dateOfRawFile(f) ?: return@filter false
            date in start..end
        }.sortedBy { it.name }
    }

    companion object {
        fun imuFile(replay: File) = File(replay.parentFile, replay.nameWithoutExtension + "." + ImuFileCodec.FILE_EXTENSION)

        fun dateOfRawFile(f: File): Time? {
            val name = f.nameWithoutExtension
            if (!name.startsWith("Rohdaten_")) return null
            return runCatching {
                LocalDateTime.parse(name.removePrefix("Rohdaten_"), DateTimeFormatter.ofPattern("yyyy-MM-dd_HH-mm-ss"))
                    .atZone(ZoneId.systemDefault()).toEpochSecond().toDouble()
            }.getOrNull()
        }

        /** Reine Rechnung: Rohdaten laden, je Abfahrt fusionieren, auf die Abfahrt kürzen. */
        fun fuse(
            runs: List<Pair<Time, Time>>, source: Source, tuning: FusionTuning,
            turns: TurnTuning = TurnTuning.standard, terrain: ElevationModel? = null, usesBarometer: Boolean = true,
        ): List<Triple<Time, Time, FusedRun?>> {
            val locations = ArrayList<LocationReading>()
            val altitudes = ArrayList<AltitudeReading>()
            val memory = ArrayList<ImuBatch>()
            val imuFiles = ArrayList<File>()
            when (source) {
                is Source.Memory -> {
                    locations += source.locations; altitudes += source.altitudes; memory += source.batches; imuFiles += source.imuFiles
                }
                is Source.Files -> for (f in source.files) {
                    val log = runCatching { ReplayParser.parse(f.readText()) }.getOrNull() ?: continue
                    for (e in log.entries) when (val ev = e.event) {
                        is SensorEvent.Location -> locations += ev.reading
                        is SensorEvent.Altitude -> altitudes += ev.reading
                        else -> {}
                    }
                    val imu = log.header.imuFile?.let { File(f.parentFile, it) } ?: imuFile(f)
                    if (imu.exists()) imuFiles += imu
                }
            }
            if (!usesBarometer) altitudes.clear()
            val data = imuFiles.mapNotNull { f -> runCatching { f.readBytes() }.getOrNull() }
            return runs.map { (start, end) ->
                val from = start - tuning.margin
                val to = end + tuning.margin
                val batches = memory.filter { it.timestamp >= from - 2 && it.timestamp <= to + 2 }.toMutableList()
                for (d in data) batches += ImuFileCodec.batches(d, from, to)
                val input = FusionInput.make(locations, altitudes, batches, start, end, tuning, terrain)
                val run = input?.let { FusionEngine.fuse(it, tuning, turns) }
                val trimmed = run?.trimmed(start, end)
                Triple(start, end, trimmed?.takeIf { it.samples.size > 10 })
            }
        }
    }
}
