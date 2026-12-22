package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.store.DayStore
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingMode

/**
 * Technik über alle Skitage (wie `TechniqueTotals.swift`): je Tag Sprünge, Kurvenlage, G-Kraft und Tempo, dazu die
 * Bestwerte („Härtester Schwung“, „Tiefste Kurvenlage“, „Längster Sprung“) für Rekorde, Trends und Sprünge.
 * Braucht die Trackpunkte mit Bewegungsdaten; ohne Bewegungssensoren bleiben die Technikwerte leer.
 */
class TechniqueTotals(
    /** Chronologisch (ältester zuerst). */
    val days: List<Day>,
    val hardestTurn: Best? = null,
    val deepestLean: Best? = null,
    val longestJump: Best? = null,
    val highestJump: Best? = null,
    val hardestLanding: Best? = null,
) {
    data class Day(
        val id: String,
        val date: Time,
        val runs: Int = 0,
        val descent: Double = 0.0,
        /** m/s */
        val topSpeed: Double = 0.0,
        val jumps: List<MotionTechnique.Jump> = emptyList(),
        val maxLean: Double? = null,
        val maxG: Double? = null,
        /** Mittlere stärkste Kurvenlage der Abfahrten (Grad). */
        val averageLean: Double? = null,
        val turns: Int = 0,
    )

    /** Ein Bestwert; [run] ist die Nummer der Abfahrt (ab 1). */
    data class Best(val value: Double, val dayID: String, val date: Time, val run: Int)

    val totalJumps: Int get() = days.sumOf { it.jumps.size }
    val totalAirtime: Double get() = days.sumOf { d -> d.jumps.sumOf { it.airtime } }
    val hasTechnique: Boolean get() = days.any { it.maxLean != null || it.jumps.isNotEmpty() }

    /** Eingabe je Tag (Datensatz, Abschnitte, Trackpunkte). */
    class Input(val day: DayRecord, val segments: List<Segment>, val points: List<TrackPoint>)

    companion object {
        /** [newestFirst]: Tage wie im Verlauf (neuester zuerst). */
        fun compute(newestFirst: List<Input>): TechniqueTotals {
            val out = ArrayList<Day>()
            var hardest: Best? = null
            var deepest: Best? = null
            var longest: Best? = null
            var highest: Best? = null
            var landing: Best? = null
            fun better(old: Best?, value: Double, day: DayRecord, run: Int) =
                if (value > (old?.value ?: Double.NEGATIVE_INFINITY)) Best(value, day.id, day.startDate, run + 1) else old
            for (input in newestFirst.reversed()) {
                val record = input.day
                if (record.mode != TrackingMode.SKI) continue
                val runs = DaySummary(input.segments).runs
                val points = input.points
                val jumps = ArrayList<MotionTechnique.Jump>()
                val leans = ArrayList<Double>()
                var maxLean: Double? = null
                var maxG: Double? = null
                var turns = 0
                runs.forEachIndexed { i, run ->
                    if (run.endIndex >= points.size || run.startIndex > run.endIndex) return@forEachIndexed
                    val tech = MotionTechnique.analyze(points.subList(run.startIndex, run.endIndex + 1), run.startIndex) ?: return@forEachIndexed
                    jumps += tech.jumps
                    turns += tech.turns
                    if (tech.maxLean > 0) {
                        leans += tech.maxLean
                        maxLean = maxOf(maxLean ?: 0.0, tech.maxLean)
                        deepest = better(deepest, tech.maxLean, record, i)
                    }
                    if (tech.maxG > 0) {
                        maxG = maxOf(maxG ?: 0.0, tech.maxG)
                        hardest = better(hardest, tech.maxG, record, i)
                    }
                    for (jump in tech.jumps) {
                        longest = better(longest, jump.airtime, record, i)
                        highest = better(highest, jump.height, record, i)
                        jump.landingG?.let { landing = better(landing, it, record, i) }
                    }
                }
                out += Day(
                    record.id, record.startDate, runs.size, record.descent, record.maxSpeed, jumps, maxLean, maxG,
                    if (leans.isEmpty()) null else leans.average(), turns,
                )
            }
            return TechniqueTotals(out, hardest, deepest, longest, highest, landing)
        }

        fun compute(store: DayStore, days: List<DayRecord>): TechniqueTotals =
            compute(days.filter { !it.isActive }.map { Input(it, store.segments(it), store.points(it)) })

        /** Gerade durch die Werte (kleinste Quadrate): Wert am Anfang und am Ende. */
        fun trend(values: List<Double>): Pair<Double, Double>? {
            if (values.size < 2) return null
            val n = values.size.toDouble()
            val mx = (n - 1) / 2
            val my = values.average()
            var sxx = 0.0
            var sxy = 0.0
            values.forEachIndexed { i, v -> sxx += (i - mx) * (i - mx); sxy += (i - mx) * (v - my) }
            if (sxx <= 0) return null
            val slope = sxy / sxx
            return (my - slope * mx) to (my + slope * (n - 1 - mx))
        }
    }
}

/** Ein Skitag als Bergsilhouette (wie `DayRelief.swift`): mit dem Lift hoch, auf der Piste runter. */
object DayRelief {
    /** [x]: 0…1 über die Zeit des Tages. */
    data class Sample(val x: Double, val altitude: Double, val kind: SegmentKind)

    /** Grob aus den Abschnitten: je Abschnitt Start- und Zielhöhe (für Listen, ohne Trackpunkte). */
    fun samples(segments: List<Segment>): List<Sample> {
        val first = segments.firstOrNull() ?: return emptyList()
        val start = first.start
        val total = maxOf(1.0, segments.last().end - start)
        return segments.flatMap { s ->
            listOf(Sample((s.start - start) / total, s.startAltitude, s.kind), Sample((s.end - start) / total, s.endAltitude, s.kind))
        }
    }

    /** Fein aus den Trackpunkten (höchstens [limit] Stützstellen), gefärbt nach Abschnitt. */
    fun samples(points: List<TrackPoint>, segments: List<Segment>, limit: Int = 400): List<Sample> {
        val first = points.firstOrNull() ?: return emptyList()
        val total = maxOf(1.0, points.last().timestamp - first.timestamp)
        val step = maxOf(1, points.size / limit)
        val out = ArrayList<Sample>()
        var seg = 0
        var i = 0
        while (i < points.size) {
            while (seg < segments.size - 1 && segments[seg].endIndex < i) seg++
            out += Sample((points[i].timestamp - first.timestamp) / total, points[i].altitude, if (segments.isEmpty()) SegmentKind.OTHER else segments[seg].kind)
            i += step
        }
        return out
    }
}
