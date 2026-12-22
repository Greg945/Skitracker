package com.greg.skitracker.core.replay

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.ImuFileWriter
import com.greg.skitracker.core.sensors.LocationConfigurable
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.sensors.SensorSource
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flow
import java.io.BufferedWriter
import java.io.File
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.Instant

/**
 * Spielt eine Replay-Datei als Sensorquelle ab (wie `ReplaySensorSource` auf iOS). Die Zeitstempel bleiben die
 * originalen, nur das Tempo lässt sich beschleunigen. `speed` = 1 Echtzeit, 60 = eine Minute pro Sekunde,
 * 0 oder unendlich = sofort.
 */
class ReplaySensorSource(
    val log: ReplayLog,
    @Volatile var speed: Double = 60.0,
    private val monotonicSeconds: () -> Double = { System.nanoTime() / 1e9 },
) : SensorSource, LocationConfigurable {
    private val _offset = MutableStateFlow(0.0)
    val currentOffset: StateFlow<Double> = _offset

    /** Wird von der `PowerPolicy` gesetzt; das Replay liefert trotzdem alle Punkte, die Änderung wird protokolliert. */
    override var configuration: LocationConfiguration = LocationConfiguration.balanced
        set(value) {
            if (value != field) configurationLog += _offset.value to value
            field = value
        }
    val configurationLog = mutableListOf<Pair<Double, LocationConfiguration>>()

    override val name: String get() = "Replay: ${log.header.name}"
    override val isAvailable: Boolean get() = log.entries.isNotEmpty()
    val progress: Double get() = if (log.duration > 0) minOf(1.0, _offset.value / log.duration) else 0.0
    val currentTruth: SegmentKind? get() = log.truthKind(_offset.value)

    override fun events(): Flow<SensorEvent> = flow {
        val entries = log.entries
        // Zeitplan gegen eine feste Uhr: Verzögerungen summieren sich nicht auf.
        var anchorTime = monotonicSeconds()
        var anchorOffset = entries.firstOrNull()?.offset ?: 0.0
        var anchorSpeed = speed
        var lastProgress = anchorTime
        for (entry in entries) {
            val s = speed
            if (s != anchorSpeed) {
                anchorTime = monotonicSeconds()
                anchorOffset = entry.offset
                anchorSpeed = s
            }
            if (s.isFinite() && s > 0) {
                val due = anchorTime + (entry.offset - anchorOffset) / s
                val wait = due - monotonicSeconds()
                if (wait > 0.001) delay((wait * 1000).toLong())
            }
            emit(entry.event)
            val now = monotonicSeconds()
            if (now - lastProgress > 0.1) {
                lastProgress = now
                _offset.value = entry.offset
            }
        }
        _offset.value = entries.lastOrNull()?.offset ?: 0.0
    }
}

/** Schreibt Rohdaten einer echten Aufzeichnung als Replay-Datei mit (wie `RawSensorRecorder` auf iOS). */
class RawSensorRecorder(directory: File, private val startDate: Double, source: String = "Android") {
    val file: File
    /** Begleitdatei für IMU-Rohdaten (existiert erst, wenn Pakete kamen). */
    val imuFile: File
    private var imuWriter: ImuFileWriter? = null
    var imuSampleCount = 0
        private set
    private val encoder = ReplayEncoder(startDate)
    private val buffer = mutableListOf<String>()
    private var lastFlush = System.currentTimeMillis()
    private var writer: BufferedWriter?
    var lineCount = 0
        private set

    init {
        directory.mkdirs()
        val fileName = baseName(startDate)
        file = File(directory, "$fileName.$FILE_EXTENSION")
        imuFile = File(directory, "$fileName.${ImuFileCodec.FILE_EXTENSION}")
        writer = file.bufferedWriter()
        writer?.write(encoder.headerLine(fileName.replace('_', ' '), source, imuFile.name))
        writer?.write("\n")
        writer?.flush()
    }

    @Synchronized
    fun record(event: SensorEvent) {
        if (event is SensorEvent.Imu) {
            recordImu(event.batch)
            return
        }
        buffer += encoder.line(event)
        lineCount++
        if (buffer.size >= FLUSH_LINE_LIMIT || System.currentTimeMillis() - lastFlush >= FLUSH_INTERVAL_MS) flush()
    }

    private fun recordImu(batch: ImuBatch) {
        if (imuWriter == null) {
            val n = batch.samples.size
            val rate = if (n > 1) (n - 1) / maxOf(batch.samples.last().uptime - batch.samples.first().uptime, 1e-3) else 0.0
            imuWriter = runCatching { ImuFileWriter(imuFile, ImuFileCodec.Header(sampleRate = Math.round(rate).toDouble(), startDate = startDate)) }.getOrNull()
        }
        imuWriter?.append(batch)
        imuSampleCount += batch.samples.size
    }

    @Synchronized
    fun flush() {
        imuWriter?.flush()
        val w = writer ?: return
        for (line in buffer) { w.write(line); w.write("\n") }
        buffer.clear()
        w.flush()
        lastFlush = System.currentTimeMillis()
    }

    @Synchronized
    fun close() {
        flush()
        imuWriter?.close()
        imuWriter = null
        writer?.close()
        writer = null
    }

    companion object {
        const val FILE_EXTENSION = "skireplay"

        /** Dateiname ohne Endung für einen Startzeitpunkt (auch zum Wiederfinden der Datei eines Tages). */
        fun baseName(startDate: Double): String = "Rohdaten_" + DateTimeFormatter.ofPattern("yyyy-MM-dd_HH-mm-ss")
            .format(Instant.ofEpochMilli((startDate * 1000).toLong()).atZone(ZoneId.systemDefault()))
        const val FLUSH_INTERVAL_MS = 30_000L
        const val FLUSH_LINE_LIMIT = 300
    }
}
