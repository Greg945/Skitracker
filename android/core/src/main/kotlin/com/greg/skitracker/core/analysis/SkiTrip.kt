package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.DaySummary
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** Ein Skiurlaub: mehrere Skitage nah beieinander (wie `SkiTrip.swift`). Nur abgeleitet, nichts gespeichert. */
data class SkiTrip(val dayIDs: List<String>, val start: Double, val end: Double) {
    /** Bleibt gleich, wenn ein weiterer Tag dazukommt. */
    val id: String get() = dayIDs[0]

    fun calendarDays(zone: ZoneId = ZoneId.systemDefault()): Int = ChronoUnit.DAYS.between(date(start, zone), date(end, zone)).toInt() + 1

    companion object {
        /** So viele Kalendertage dürfen zwei Skitage auseinanderliegen (3 = zwei Ruhetage dazwischen). */
        const val MAX_DAY_DISTANCE = 3

        fun date(t: Double, zone: ZoneId): LocalDate = Instant.ofEpochMilli((t * 1000).toLong()).atZone(zone).toLocalDate()

        /** Alle Urlaube mit mindestens zwei verschiedenen Kalendertagen, der neueste zuerst. */
        fun all(days: List<Pair<String, Double>>, zone: ZoneId = ZoneId.systemDefault()): List<SkiTrip> {
            val trips = mutableListOf<SkiTrip>()
            for ((id, t) in days.sortedBy { it.second }) {
                val last = trips.lastOrNull()
                if (last != null && ChronoUnit.DAYS.between(date(last.end, zone), date(t, zone)) <= MAX_DAY_DISTANCE) {
                    trips[trips.lastIndex] = last.copy(dayIDs = last.dayIDs + id, end = t)
                } else trips.add(SkiTrip(listOf(id), t, t))
            }
            return trips.filter { it.calendarDays(zone) > 1 }.reversed()
        }
    }
}

/** Summen und Vergleiche eines Urlaubs. */
class TripSummary(inputs: List<DayInput>, distances: Map<String, Double>, topSpeeds: Map<String, Double>, known: Set<String>) {
    data class Day(val id: String, val date: Double, val runs: Int, val descent: Double, val distance: Double, val topSpeed: Double, val skiing: Double)

    val days = mutableListOf<Day>()
    var lifts = 0; private set
    val time = mutableMapOf<SegmentKind, Double>()
    /** Verschiedene Pisten (`groupKey`) mit Anzahl der Abfahrten. */
    val pistes = mutableMapOf<String, Int>()
    /** Pisten, die vor dem Urlaub noch nie gefahren wurden. */
    val newPistes: Set<String>
    val records = RecordBook(inputs)

    init {
        for (input in inputs.sortedBy { it.date }) {
            val s = DaySummary(input.segments)
            days.add(Day(input.id, input.date, s.runs.size, input.descent ?: s.runs.sumOf { it.descent },
                distances[input.id] ?: s.runDistance, topSpeeds[input.id] ?: 0.0, s.time(SegmentKind.RUN)))
            lifts += s.lifts.size
            for (k in SegmentKind.entries) s.time(k).takeIf { it > 0 }?.let { time[k] = (time[k] ?: 0.0) + it }
            for ((k, v) in s.pisteCounts) pistes[k] = (pistes[k] ?: 0) + v
        }
        newPistes = pistes.keys - known
    }

    val runs: Int get() = days.sumOf { it.runs }
    val descent: Double get() = days.sumOf { it.descent }
    val distance: Double get() = days.sumOf { it.distance }
    val topSpeed: Double get() = days.maxOfOrNull { it.topSpeed } ?: 0.0
    val best: Day? get() = days.maxByOrNull { it.descent }

    /** Verhältnis Fahren zu Anstehen und Liftfahren sagt mehr als die Gesamtzeit. */
    fun share(kind: SegmentKind): Double {
        val total = time.values.sum()
        return if (total > 0) (time[kind] ?: 0.0) / total else 0.0
    }
}
