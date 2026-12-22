package com.greg.skitracker.core.replay

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.sensors.AbsoluteAltitudeReading
import com.greg.skitracker.core.sensors.ActivityReading
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.MotionFeatureExtractor
import com.greg.skitracker.core.sensors.MotionReading
import com.greg.skitracker.core.sensors.MotionSample
import com.greg.skitracker.core.sensors.MotionTuning
import com.greg.skitracker.core.sensors.QuaternionConvention
import com.greg.skitracker.core.sensors.SensorEvent
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.time.format.DateTimeFormatter

/**
 * Eine geladene Replay-Datei (`.skireplay`, JSON Lines). Format siehe docs/formats.md.
 * Gegenstück zu `Infrastructure/Replay/ReplayLog.swift`.
 */
data class ReplayLog(
    val header: Header,
    val entries: List<Entry>,
    val truth: List<TruthMarker>,
) {
    data class Header(
        val version: Int,
        val name: String,
        val startDate: Time,
        val source: String?,
        /** Sollwerte bei synthetischen Replays. */
        val expected: Expected?,
        /** Begleitdatei mit IMU-Rohdaten (`.skimotion`), falls vorhanden. */
        val imuFile: String? = null,
    )

    @Serializable
    data class Expected(
        val distance: Double,
        val ascent: Double,
        val descent: Double,
        val maxSpeed: Double,
        val movingTime: Double,
        val runs: Int,
        val lifts: Int,
    )

    data class Entry(val offset: Double, val event: SensorEvent)

    data class TruthMarker(val offset: Double, val kind: SegmentKind, val keys: List<String>? = null)

    val duration: Double get() = entries.lastOrNull()?.offset ?: 0.0

    /** Soll-Segment zu einem Zeitpunkt (nur bei synthetischen Replays vorhanden). */
    fun truthKind(offset: Double): SegmentKind? = truth.lastOrNull { it.offset <= offset }?.kind
}

class ReplayException(message: String) : Exception(message)

object ReplayParser {
    const val SUPPORTED_VERSION = 1
    private val json = Json { ignoreUnknownKeys = true }

    fun parse(text: String): ReplayLog {
        val lines = text.split('\n').filter { it.isNotBlank() }
        if (lines.isEmpty()) throw ReplayException("Die Replay-Datei ist leer.")
        val head = runCatching { json.parseToJsonElement(lines[0]).jsonObject }.getOrNull()
        if (head == null || head.str("type") != "header") throw ReplayException("Die erste Zeile ist kein gültiger Header.")
        val version = head.int("version") ?: throw ReplayException("Die erste Zeile ist kein gültiger Header.")
        if (version > SUPPORTED_VERSION) throw ReplayException("Replay-Version $version wird nicht unterstützt.")
        val startDate = head.str("startDate")?.let { parseIso(it) }
            ?: throw ReplayException("Die erste Zeile ist kein gültiger Header.")
        val header = ReplayLog.Header(
            version = version,
            name = head.str("name") ?: throw ReplayException("Die erste Zeile ist kein gültiger Header."),
            startDate = startDate,
            source = head.str("source"),
            expected = head["expected"]?.let { runCatching { json.decodeFromJsonElement(ReplayLog.Expected.serializer(), it) }.getOrNull() },
            imuFile = head.str("imuFile"),
        )

        val entries = ArrayList<ReplayLog.Entry>(lines.size)
        val truth = mutableListOf<ReplayLog.TruthMarker>()
        for (index in 1 until lines.size) {
            val lineNo = index + 1
            val r = runCatching { json.parseToJsonElement(lines[index]).jsonObject }.getOrNull()
                ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
            val t = r.dbl("t") ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
            val type = r.str("type") ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
            val date = startDate + t
            val event: SensorEvent = when (type) {
                "location" -> {
                    val lat = r.dbl("lat") ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
                    val lon = r.dbl("lon") ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
                    SensorEvent.Location(
                        LocationReading(
                            timestamp = date, coordinate = GeoPoint(lat, lon), altitude = r.dbl("alt"),
                            horizontalAccuracy = r.dbl("hAcc") ?: 10.0, verticalAccuracy = r.dbl("vAcc"),
                            speed = r.dbl("speed"), speedAccuracy = r.dbl("speedAcc"),
                            course = r.dbl("course"), courseAccuracy = r.dbl("courseAcc"),
                        ),
                    )
                }
                "altitude" -> {
                    val rel = r.dbl("rel") ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
                    SensorEvent.Altitude(AltitudeReading(date, rel, r.dbl("pressure")))
                }
                "activity" -> SensorEvent.Activity(
                    ActivityReading(
                        timestamp = date,
                        kind = ActivityReading.Kind.fromRaw(r.str("activity")) ?: ActivityReading.Kind.UNKNOWN,
                        confidence = ActivityReading.Confidence.fromRaw(r.str("confidence")) ?: ActivityReading.Confidence.LOW,
                        since = r.dbl("since")?.let { startDate + it },
                    ),
                )
                "absAltitude" -> {
                    val alt = r.dbl("alt") ?: throw ReplayException("Zeile $lineNo ist fehlerhaft.")
                    SensorEvent.AbsoluteAltitude(AbsoluteAltitudeReading(date, alt, r.dbl("acc") ?: 10.0, r.dbl("prec") ?: 1.0))
                }
                "motion" -> SensorEvent.Motion(
                    MotionReading(
                        timestamp = date, peakAcceleration = r.dbl("peak") ?: 0.0, vibration = r.dbl("rms") ?: 0.0,
                        rotation = r.dbl("rot") ?: 0.0, sampleCount = r.int("n") ?: 0, yawRate = r.dbl("yaw"),
                        turnSwitches = r.int("turns"), maxG = r.dbl("maxG"), minG = r.dbl("minG"), airtime = r.dbl("air"),
                        meanYawRate = r.dbl("yawMean"), yawAngle = r.dbl("yawAngle"), peakAge = r.dbl("peakAge"),
                    ),
                )
                "truth" -> {
                    SegmentKind.fromRaw(r.str("kind"))?.let { kind ->
                        truth.add(ReplayLog.TruthMarker(t, kind, r["keys"]?.jsonArray?.map { it.jsonPrimitive.content }))
                    }
                    continue
                }
                else -> continue
            }
            entries.add(ReplayLog.Entry(t, event))
        }
        entries.sortBy { it.offset } // stabil
        return ReplayLog(header, entries, truth)
    }

    /**
     * Hängt die IMU-Pakete einer `.skimotion`-Datei als `Imu`-Ereignisse an. Hat das Replay keine `motion`-Zeilen
     * (synthetische Replays), entstehen die Sekunden-Zusammenfassungen aus den Rohdaten wie live.
     */
    fun attachImu(data: ByteArray, log: ReplayLog, tuning: MotionTuning = MotionTuning.standard): ReplayLog {
        val batches = runCatching { ImuFileCodec.decode(data).second }.getOrNull()
        if (batches.isNullOrEmpty()) return log
        val start = log.header.startDate
        val added = batches.mapTo(mutableListOf()) { ReplayLog.Entry(it.timestamp - start, SensorEvent.Imu(it)) }
        if (log.entries.none { it.event is SensorEvent.Motion }) {
            val convention = QuaternionConvention.detect(batches.take(30).flatMap { it.samples })
            val extractor = MotionFeatureExtractor(tuning)
            for (batch in batches) for (s in batch.samples) {
                val g = convention.gravity(s.q)
                val features = extractor.add(MotionSample(s.uptime, s.f - g, g, s.w)) ?: continue
                val date = batch.date(s)
                added.add(ReplayLog.Entry(date - start, SensorEvent.Motion(MotionReading(date, features))))
            }
        }
        return log.copy(entries = (log.entries + added).sortedBy { it.offset })
    }

    fun parseIso(s: String): Time {
        val i = Instant.parse(s)
        return i.epochSecond + i.nano / 1e9
    }

    private fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun JsonObject.dbl(k: String) = (this[k] as? JsonPrimitive)?.doubleOrNull
    private fun JsonObject.int(k: String) = (this[k] as? JsonPrimitive)?.intOrNull
}

/** Schreibt Sensorereignisse im Replay-Format (gleich wie iOS `ReplayEncoder`). */
class ReplayEncoder(val startDate: Time) {
    fun headerLine(name: String, source: String, imuFile: String? = null): String = buildJsonObject {
        // Schlüssel sortiert wie auf iOS
        imuFile?.let { put("imuFile", it) }
        put("name", name)
        put("source", source)
        put("startDate", formatIso(startDate))
        put("type", "header")
        put("version", ReplayParser.SUPPORTED_VERSION)
    }.toString()

    fun line(event: SensorEvent): String {
        val fields = sortedMapOf<String, Any>()
        fields["t"] = round(event.timestamp - startDate, 3)
        when (event) {
            is SensorEvent.Location -> {
                val l = event.reading
                fields["type"] = "location"
                fields["lat"] = round(l.coordinate.latitude, 7)
                fields["lon"] = round(l.coordinate.longitude, 7)
                l.altitude?.let { fields["alt"] = round(it, 2) }
                fields["hAcc"] = round(l.horizontalAccuracy, 2)
                l.verticalAccuracy?.let { fields["vAcc"] = round(it, 2) }
                l.speed?.let { fields["speed"] = round(it, 3) }
                l.speedAccuracy?.let { fields["speedAcc"] = round(it, 3) }
                l.course?.let { fields["course"] = round(it, 1) }
                l.courseAccuracy?.let { fields["courseAcc"] = round(it, 1) }
            }
            is SensorEvent.Altitude -> {
                fields["type"] = "altitude"
                fields["rel"] = round(event.reading.relativeAltitude, 3)
                event.reading.pressure?.let { fields["pressure"] = round(it, 4) }
            }
            is SensorEvent.Activity -> {
                val a = event.reading
                fields["type"] = "activity"
                fields["activity"] = a.kind.raw
                fields["confidence"] = a.confidence.raw
                a.since?.let { fields["since"] = round(it - startDate, 1) }
            }
            is SensorEvent.AbsoluteAltitude -> {
                val a = event.reading
                fields["type"] = "absAltitude"
                fields["alt"] = round(a.altitude, 2)
                fields["acc"] = round(a.accuracy, 2)
                fields["prec"] = round(a.precision, 2)
            }
            is SensorEvent.Motion -> {
                val m = event.reading
                fields["type"] = "motion"
                fields["peak"] = round(m.peakAcceleration, 3)
                fields["rms"] = round(m.vibration, 3)
                fields["rot"] = round(m.rotation, 3)
                fields["n"] = m.sampleCount
                m.yawRate?.let { fields["yaw"] = round(it, 3) }
                m.turnSwitches?.let { fields["turns"] = it }
                m.maxG?.let { fields["maxG"] = round(it, 3) }
                m.minG?.let { fields["minG"] = round(it, 3) }
                m.airtime?.let { fields["air"] = round(it, 2) }
                m.meanYawRate?.let { fields["yawMean"] = round(it, 3) }
                m.yawAngle?.let { fields["yawAngle"] = round(it, 3) }
                m.peakAge?.let { fields["peakAge"] = round(it, 2) }
            }
            is SensorEvent.Imu -> {
                // Rohdaten stehen in der Begleitdatei (`.skimotion`); hier nur ein Hinweis, den der Parser überspringt.
                fields["type"] = "imu"
                fields["n"] = event.batch.samples.size
            }
        }
        return buildJsonObject {
            for ((k, v) in fields) when (v) {
                is String -> put(k, v)
                is Int -> put(k, v)
                is Double -> put(k, v)
            }
        }.toString()
    }

    companion object {
        fun round(value: Double, digits: Int): Double =
            if (!value.isFinite()) value else BigDecimal(value).setScale(digits, RoundingMode.HALF_UP).toDouble()

        fun formatIso(t: Time): String =
            DateTimeFormatter.ISO_INSTANT.format(Instant.ofEpochSecond(t.toLong()))
    }
}

