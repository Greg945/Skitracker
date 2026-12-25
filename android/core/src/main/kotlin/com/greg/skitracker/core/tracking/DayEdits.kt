package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.replay.ReplayParser
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlin.math.max
import kotlin.math.min

/**
 * Korrekturen an einem gespeicherten Skitag (wie `DayEdits` auf iOS). Die Trackpunkte bleiben unverändert
 * gespeichert, die Korrekturen liegen daneben und lassen sich jederzeit zurücknehmen.
 */
@Serializable
data class DayEdits(
    /** Alles davor bzw. danach zählt nicht zum Tag (z. B. die Heimfahrt im Auto). */
    val trimStart: Time? = null,
    val trimEnd: Time? = null,
    /** Von Hand geänderte Abschnitte. */
    val kinds: List<KindChange> = emptyList(),
    /** Höhe nur aus dem GPS, als hätte es kein Barometer gegeben (null = nein; fehlt in Backups vor 4.5). */
    val gpsAltitudeOnly: Boolean? = null,
    /** Werte des Tages vor der ersten Korrektur, zum Zurücknehmen. */
    val original: Totals? = null,
) {
    @Serializable
    data class KindChange(val start: Time, val end: Time, val kind: SegmentKind)

    /** Kennzahlen eines Tages, wie sie am Tag stehen. */
    @Serializable
    data class Totals(
        val startDate: Time,
        val endDate: Time? = null,
        val distance: Double,
        val movingTime: Double,
        val maxSpeed: Double,
        val ascent: Double,
        val descent: Double,
        val maxAltitude: Double? = null,
        val minAltitude: Double? = null,
    )

    val isEmpty: Boolean get() = trimStart == null && trimEnd == null && kinds.isEmpty() && !usesGpsAltitudeOnly
    val isTrimmed: Boolean get() = trimStart != null || trimEnd != null
    val usesGpsAltitudeOnly: Boolean get() = gpsAltitudeOnly ?: false

    /** Punkte so, wie sie nach den Korrekturen zählen. Danach [VerticalReanalysis] anwenden. */
    fun adjust(points: List<TrackPoint>): List<TrackPoint> = trim(applyAltitudeSource(points))

    /** Ohne Barometer: Alle Punkte gelten als GPS-Höhe, die [VerticalReanalysis] rechnet sie dann aus den gespeicherten
     *  GPS-Höhen neu. Hat der Tag zu wenige davon (ältere Aufzeichnungen), bleibt er, wie er ist. */
    fun applyAltitudeSource(points: List<TrackPoint>): List<TrackPoint> {
        if (!usesGpsAltitudeOnly || !hasGpsAltitude(points)) return points
        return points.map { it.copy(altitudeSource = AltitudeSource.GPS) }
    }

    fun trim(points: List<TrackPoint>): List<TrackPoint> {
        if (!isTrimmed) return points
        return points.filter { p -> (trimStart?.let { p.timestamp >= it } ?: true) && (trimEnd?.let { p.timestamp <= it } ?: true) }
    }

    /** Art eines Abschnitts ändern; eine frühere Änderung am selben Stück wird ersetzt. */
    fun setKind(kind: SegmentKind, start: Time, end: Time): DayEdits =
        copy(kinds = (kinds.filterNot { it.start < end && it.end > start } + KindChange(start, end, kind)).sortedBy { it.start })

    /** Von Hand gewählte Arten auf die erkannten Abschnitte legen (mehr als die Hälfte muss überlappen). */
    fun apply(segments: List<Segment>): List<Segment> {
        if (kinds.isEmpty()) return segments
        return segments.map { s ->
            val change = kinds.firstOrNull { c -> min(c.end, s.end) - max(c.start, s.start) > 0.5 * max(s.duration, 1.0) }
            if (change == null) s else s.copy(kind = change.kind)
        }
    }

    /** Für das Backup (ISO 8601 wie iOS, Schlüssel sortiert). */
    fun toJson(): JsonObject = buildJsonObject {
        if (usesGpsAltitudeOnly) put("gpsAltitudeOnly", true)
        put("kinds", buildJsonArray {
            for (k in kinds) add(buildJsonObject {
                put("end", BackupFile.iso(k.end)); put("kind", k.kind.raw); put("start", BackupFile.iso(k.start))
            })
        })
        original?.let { o ->
            put("original", buildJsonObject {
                put("ascent", o.ascent); put("descent", o.descent); put("distance", o.distance)
                o.endDate?.let { put("endDate", BackupFile.iso(it)) }
                o.maxAltitude?.let { put("maxAltitude", it) }
                put("maxSpeed", o.maxSpeed)
                o.minAltitude?.let { put("minAltitude", it) }
                put("movingTime", o.movingTime)
                put("startDate", BackupFile.iso(o.startDate))
            })
        }
        trimEnd?.let { put("trimEnd", BackupFile.iso(it)) }
        trimStart?.let { put("trimStart", BackupFile.iso(it)) }
    }

    companion object {
        fun fromJson(o: JsonObject): DayEdits {
            fun JsonObject.date(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content?.let { ReplayParser.parseIso(it) }
            fun JsonObject.num(k: String) = (this[k] as? JsonPrimitive)?.doubleOrNull
            val kinds = (o["kinds"] as? JsonArray)?.mapNotNull { e ->
                val k = e as? JsonObject ?: return@mapNotNull null
                KindChange(k.date("start") ?: return@mapNotNull null, k.date("end") ?: return@mapNotNull null,
                    SegmentKind.fromRaw((k["kind"] as? JsonPrimitive)?.content) ?: return@mapNotNull null)
            } ?: emptyList()
            val original = (o["original"] as? JsonObject)?.let { t ->
                Totals(
                    startDate = t.date("startDate") ?: return@let null, endDate = t.date("endDate"),
                    distance = t.num("distance") ?: 0.0, movingTime = t.num("movingTime") ?: 0.0,
                    maxSpeed = t.num("maxSpeed") ?: 0.0, ascent = t.num("ascent") ?: 0.0, descent = t.num("descent") ?: 0.0,
                    maxAltitude = t.num("maxAltitude"), minAltitude = t.num("minAltitude"),
                )
            }
            val gpsOnly = (o["gpsAltitudeOnly"] as? JsonPrimitive)?.booleanOrNull?.takeIf { it }
            return DayEdits(o.date("trimStart"), o.date("trimEnd"), kinds, gpsOnly, original)
        }

        /** Genug brauchbare GPS-Höhen, um den Tag ohne Barometer zu rechnen. */
        fun hasGpsAltitude(points: List<TrackPoint>, tuning: VerticalTuning = VerticalTuning.standard): Boolean =
            points.count { it.gpsAltitude != null && tuning.usableAccuracy(it.gpsVerticalAccuracy) != null } >= tuning.referenceFixes

        /** Tageswerte neu aus den übrigen Punkten. */
        fun totals(points: List<TrackPoint>, tuning: SegmentTuning, end: Time?): Totals? {
            if (points.size < 2) return null
            val all = SegmentDetector.makeSegment(SegmentKind.OTHER, points, 0, points.size - 1, tuning)
            var moving = 0.0; var inGaps = 0.0; var gapTime = 0.0
            for (i in 1 until points.size) {
                val dt = points[i].timestamp - points[i - 1].timestamp
                if (dt > 0 && dt <= tuning.maxGapForDistance && points[i].speed >= tuning.stationarySpeed) moving += dt
                if (dt > tuning.maxGapForDistance && maxOf(points[i - 1].speed, points[i].speed) >= tuning.stationarySpeed) {
                    val way = GapDistance.afterLongGap(com.greg.skitracker.core.geo.GeoMath.distance(points[i - 1].coordinate, points[i].coordinate), dt)
                    if (way > 0) { inGaps += way; gapTime += dt }
                }
            }
            if (inGaps > 0) moving += GapDistance.movingTime(inGaps, gapTime, if (moving > 0) (all.distance - inGaps) / moving else 0.0)
            val (ascent, descent) = DayAnalyzer.elevation(points, tuning)
            return Totals(
                startDate = points.first().timestamp, endDate = end ?: points.last().timestamp,
                distance = all.distance, movingTime = moving, maxSpeed = all.maxSpeed, ascent = ascent, descent = descent,
                maxAltitude = points.maxOf { it.altitude }, minAltitude = points.minOf { it.altitude },
            )
        }

        /** Vorschlag für das Ende: Fährt man nach dem letzten Lift bzw. der letzten Abfahrt noch schnell weiter
         *  und verlässt dabei das Skigebiet, war das wohl das Auto oder der Bus. */
        fun suggestedEnd(points: List<TrackPoint>, segments: List<Segment>, isInside: (GeoPoint) -> Boolean): Time? {
            val left = points.indexOfLast { isInside(it.coordinate) }
            if (left < 0 || left >= points.size - 1) return null
            val after = points.subList(left + 1, points.size)
            if (after.last().timestamp - after.first().timestamp <= 120 || after.none { it.speed > 8 }) return null
            val ride = segments.lastOrNull { (it.kind == SegmentKind.RUN || it.kind == SegmentKind.LIFT) && it.endIndex <= left }
            return ride?.end ?: points[left].timestamp
        }
    }
}

/** Wann die Tempo-Mitteilung einen neuen Wert bekommt: auf der Piste zügig, im Lift und in der Pause selten (wie iOS). */
data class LockScreenPace(
    /** Etwas kürzer als der Herzschlag der Aufzeichnung (3 s), s. */
    val runInterval: Double = 2.0,
    val restInterval: Double = 20.0,
    /** Kleinere Unterschiede auf der Piste nicht melden, km/h. */
    val minSpeedChange: Int = 2,
    /** Unverändert so oft auffrischen, damit der Wert nicht als alt gilt, s. */
    val refreshInterval: Double = 45.0,
) {
    data class Value(val speed: Int, val maxSpeed: Int, val isRun: Boolean, val activity: String)

    fun shouldUpdate(old: Value?, new: Value, elapsed: Double): Boolean {
        if (old == null) return true
        if (elapsed < runInterval) return false
        if (elapsed >= refreshInterval) return true
        if (new.activity != old.activity || new.maxSpeed != old.maxSpeed) return true
        if (new.speed == 0 && old.speed != 0) return new.isRun || elapsed >= restInterval
        if (!new.isRun) return new.speed != old.speed && elapsed >= restInterval
        return kotlin.math.abs(new.speed - old.speed) >= minSpeedChange
    }
}
