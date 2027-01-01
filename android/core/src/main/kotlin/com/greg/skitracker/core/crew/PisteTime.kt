package com.greg.skitracker.core.crew

import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.analysis.RunDuel
import com.greg.skitracker.core.analysis.points
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * Deine beste Fahrt auf einer Piste in zehn Durchgangszeiten, klein genug zum Teilen (wie `PisteTime.swift`, Format in `docs/formats.md`).
 * Die Messstellen liegen bei allen Handys gleich: bei 5, 15 … 95 % der Pistenlinie aus dem Skigebiets-Paket. Die Ränder fehlen mit
 * Absicht, denn dort beginnt und endet jeder woanders.
 */
data class PisteTime(
    /** Beginn der Fahrt, ganze Sekunden seit 1970. */
    val t: Long,
    /** Höchsttempo auf der Piste, km/h. */
    val topSpeed: Int,
    /** Länge der Pistenlinie, m: Andere Skigebiets-Daten, andere Messstellen, dann gibt es keinen Vergleich. */
    val length: Int,
    /** Nummer der ersten erreichten Messstelle (0 bis 9). */
    val first: Int,
    /** Zeit ab der ersten erreichten Messstelle, Zehntelsekunden. Beginnt mit 0. */
    val splits: List<Int>,
) {
    private val last: Int get() = first + splits.size - 1
    /** Zeit je Abschnitt: Damit lassen sich Fahrten vergleichen, die verschieden viel von der Piste haben. */
    internal val pace: Double get() = splits.last().toDouble() / (splits.size - 1)

    /** Zeit von der ersten bis zur letzten Messstelle, s. */
    val seconds: Double get() = splits.last() / 10.0

    private fun at(station: Int) = splits[station - first] / 10.0

    internal fun toJson(): JsonObject = buildJsonObject {
        put("i", first); put("l", length); put("s", buildJsonArray { splits.forEach { add(it) } }); put("t", t); put("v", topSpeed)
    }

    enum class Part { TOP, MIDDLE, BOTTOM }

    /** Zwei Fahrten auf dem gemeinsamen Stück. Negativ = die erste (deine) war schneller, s. */
    data class Duel(val mine: Double, val other: Double, val length: Double, val parts: Map<Part, Double>) {
        val gap: Double get() = mine - other
        /** Wo du am meisten verlierst bzw. gewinnst; null = nirgends nennenswert. */
        val worst: Map.Entry<Part, Double>? get() = parts.entries.maxByOrNull { it.value }?.takeIf { it.value >= RunDuel.MIN_CHANGE }
        val best: Map.Entry<Part, Double>? get() = parts.entries.minByOrNull { it.value }?.takeIf { it.value <= -RunDuel.MIN_CHANGE }
    }

    /** null, wenn sich beide nicht auf mindestens 300 m vergleichen lassen. */
    fun duel(other: PisteTime): Duel? {
        if (abs(length - other.length) > SAME_LINE) return null
        val a = maxOf(first, other.first)
        val b = minOf(last, other.last)
        val meters = (b - a) * length / STATIONS.toDouble()
        if (b - a < 3 || meters < RunDuel.MIN_LENGTH) return null
        fun gap(from: Int, to: Int) = (at(to) - at(from)) - (other.at(to) - other.at(from))
        val one = a + ((b - a) / 3.0).roundToInt()
        val two = a + ((b - a) * 2 / 3.0).roundToInt()
        return Duel(at(b) - at(a), other.at(b) - other.at(a), meters, mapOf(Part.TOP to gap(a, one), Part.MIDDLE to gap(one, two), Part.BOTTOM to gap(two, b)))
    }

    companion object {
        const val STATIONS = 10
        /** So viele Messstellen muss eine Fahrt am Stück haben (7 von 10 = rund 60 % der Piste), sonst wäre es nur ein Zipfel. */
        const val MIN_STATIONS = 7
        /** Kürzere Pisten lohnen keinen Vergleich, m. */
        const val MIN_LINE = 400.0
        private const val SAME_LINE = 15

        /** Tolerant und begrenzt, die Werte kommen auch von anderen Geräten. null = unlesbar. */
        internal fun fromJson(e: JsonElement): PisteTime? {
            val o = e as? JsonObject ?: return null
            fun int(k: String) = (o[k] as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull
            val splits = (o["s"] as? JsonArray)?.map { (it as? JsonPrimitive)?.intOrNull ?: return null } ?: return null
            val first = int("i") ?: return null
            val length = int("l")?.takeIf { it in 1..50_000 } ?: return null
            if (first < 0 || splits.size < 2 || first + splits.size > STATIONS) return null
            if (splits[0] != 0 || splits.zipWithNext().any { (a, b) -> b <= a } || splits.last() > 360_000) return null
            return PisteTime((o["t"] as? JsonPrimitive)?.longOrNull ?: 0, (int("v") ?: 0).coerceIn(0, 250), length, first, splits)
        }

        /** Die bessere von zweien. */
        fun better(a: PisteTime?, b: PisteTime): PisteTime = if (a == null || b.pace < a.pace) b else a

        /** Das Beste je Piste aus mehreren Tagen. */
        fun merge(days: Iterable<Map<String, PisteTime>>): Map<String, PisteTime> {
            val out = HashMap<String, PisteTime>()
            for (d in days) for ((k, v) in d) out[k] = better(out[k], v)
            return out
        }
    }

    /** Die Pistenlinien eines Skigebiets mit ihren Messstellen. Eine Linie wird erst berechnet, wenn sie gebraucht wird. */
    class Course(private val resort: Resort) {
        class Line(val center: RunDuel.CenterLine, val length: Double)

        private val lines = HashMap<String, Line?>()

        @Synchronized
        fun line(key: String): Line? = lines.getOrPut(key) {
            val samples = PisteProfile.all(resort.pistes.filter { it.groupKey == key }, terrain = null, PisteProfile.Tuning(maxProfiles = 1)).firstOrNull()?.samples
            RunDuel.CenterLine.along(samples?.map { it.coordinate } ?: emptyList())?.let { Line(it, it.length) }?.takeIf { it.length >= MIN_LINE }
        }

        /** Eine Fahrt auf der Piste [key]; null, wenn sie zu wenig davon hat. */
        fun time(key: String, points: List<TrackPoint>): PisteTime? {
            val line = line(key) ?: return null
            val p = line.center.progress(points)
            if (p.size < 2) return null
            val times = (0 until STATIONS).map { k ->
                val along = (k + 0.5) / STATIONS * line.length
                val i = p.indexOfFirst { it.along >= along }
                if (i <= 0) null else {
                    val a = p[i - 1]; val b = p[i]
                    a.time + (b.time - a.time) * (along - a.along) / (b.along - a.along)
                }
            }
            val first = times.indexOfFirst { it != null }
            if (first < 0) return null
            val run = times.drop(first).takeWhile { it != null }.map { it!! }
            if (run.size < MIN_STATIONS) return null
            val splits = run.map { ((it - run[0]) * 10).roundToInt() }
            if (splits.zipWithNext().any { (a, b) -> b <= a }) return null
            return PisteTime(points[0].timestamp.roundToLong(), (points.maxOf { it.speed } * 3.6).roundToInt(), line.length.roundToInt(), first, splits)
        }

        /** Die besten Fahrten eines Skitags je Piste. */
        fun times(segments: List<Segment>, points: List<TrackPoint>): Map<String, PisteTime> {
            val out = HashMap<String, PisteTime>()
            for (run in segments) {
                if (run.kind != SegmentKind.RUN) continue
                for (key in run.matches.orEmpty().mapNotNull { it.key }.toSet()) {
                    if (!key.startsWith("piste:")) continue
                    time(key, run.points(key, points) ?: continue)?.let { out[key] = better(out[key], it) }
                }
            }
            return out
        }
    }
}
