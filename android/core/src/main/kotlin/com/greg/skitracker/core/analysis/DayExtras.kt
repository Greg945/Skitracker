package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs

/**
 * Eine Abfahrt gegen deine anderen Fahrten auf derselben Piste: schnellste, Abstand zur Bestzeit, Platz
 * (wie `PisteComparison.swift`). Verglichen wird nur, was vergleichbar ist: dieselbe Piste und fast dieselbe Strecke
 * darauf. Wer oben später einsteigt oder unten früher abbiegt, bekommt sonst eine Bestzeit geschenkt.
 */
data class PisteComparison(
    /** `Piste.groupKey` */
    val key: String,
    /** Zeit auf der Piste, s. */
    val duration: Double,
    /** Beste andere Fahrt. */
    val bestOther: Double,
    val bestOtherDate: Time,
    /** 1 = schnellste. */
    val rank: Int,
    /** Vergleichbare Fahrten, diese mitgezählt. */
    val count: Int,
    /** Die ganze Abfahrt der besten anderen Fahrt und ihr Tag, für den Vergleich Meter für Meter ([RunDuel]). */
    val bestOtherSegment: Segment? = null,
    val bestOtherDay: String? = null,
) {
    /** Rückstand auf die beste andere Fahrt, s; negativ = schneller. */
    val gap: Double get() = duration - bestOther
    val isBest: Boolean get() = rank == 1

    companion object {
        /** So weit darf die Strecke auf der Piste abweichen. */
        const val DISTANCE_TOLERANCE = 0.12
        /** Kürzere Stücke sind zu ungenau für einen Vergleich, m. */
        const val MIN_DISTANCE = 300.0

        /** null, wenn es keine zweite vergleichbare Fahrt gibt. */
        fun of(run: Segment, days: List<DayInput>): PisteComparison? {
            if (run.kind != SegmentKind.RUN) return null
            val key = run.primaryKey ?: return null
            if (!key.startsWith("piste:")) return null
            val rides = ElementStats(key, days).rides
            val self = rides.firstOrNull { it.start == run.start } ?: return null
            if (self.duration <= 0 || self.distance < MIN_DISTANCE) return null
            val others = rides.filter {
                it.start != run.start && it.duration > 0 && abs(it.distance - self.distance) <= DISTANCE_TOLERANCE * self.distance
            }
            val best = others.minByOrNull { it.duration } ?: return null
            return PisteComparison(
                key, self.duration, best.duration, best.start,
                rank = 1 + others.count { it.duration < self.duration }, count = others.size + 1,
                bestOtherSegment = best.segment, bestOtherDay = best.dayID,
            )
        }
    }
}

/**
 * Was an einem Skitag besonders war: neue Rekorde und zum ersten Mal gefahrene Pisten, für den
 * Rückblick direkt nach dem Beenden (wie `DayHighlights.swift`).
 */
data class DayHighlights(
    /** Neue Rekorde, verglichen mit allen Tagen davor. */
    val records: List<RecordBook.Entry>,
    /** Pisten mit Nummer, die an diesem Tag zum ersten Mal dabei waren (`Piste.groupKey`). */
    val newPistes: List<String>,
    val isFirstDay: Boolean,
) {
    companion object {
        fun compute(day: DayInput, before: List<DayInput>, countedPistes: Set<String>): DayHighlights {
            val old = RecordBook(before)
            val all = RecordBook(before + day)
            val records = all.orderedEntries.filter { it.dayID == day.id && it.value > (old.entry(it.kind)?.value ?: 0.0) }
            val driven = DaySummary(day.segments).pisteCounts.keys
            val fresh = driven.filter { it in countedPistes && old.pistes[it] == null }
            return DayHighlights(
                if (before.isEmpty()) emptyList() else records,
                fresh.sortedWith { a, b -> PisteCollection.naturalCompare(a, b) },
                before.isEmpty(),
            )
        }
    }
}

/** Ein Winter: 1. Juli bis 30. Juni. Fasst Skitage zu „Winter 2026/27“ zusammen (wie `SkiSeason.swift`). */
data class SkiSeason(
    /** Jahr, in dem der Winter beginnt (2026 für 2026/27). */
    val startYear: Int,
) : Comparable<SkiSeason> {
    /** „2026/27“ */
    val name: String get() = "$startYear/" + "%02d".format((startYear + 1) % 100)

    override fun compareTo(other: SkiSeason) = startYear.compareTo(other.startYear)

    companion object {
        /** Ab diesem Monat zählt ein Tag zum nächsten Winter. */
        const val FIRST_MONTH = 7

        fun containing(date: Time, zone: ZoneId = ZoneId.systemDefault()): SkiSeason {
            val d = Instant.ofEpochMilli((date * 1000).toLong()).atZone(zone)
            return SkiSeason(if (d.monthValue >= FIRST_MONTH) d.year else d.year - 1)
        }

        /** Alle Winter mit mindestens einem Tag, der neueste zuerst. */
        fun all(dates: List<Time>, zone: ZoneId = ZoneId.systemDefault()): List<SkiSeason> =
            dates.map { containing(it, zone) }.toSet().sortedDescending()
    }
}

/** Welche Tage ein Bildschirm zusammenzählt. */
sealed interface SeasonFilter {
    /** Der neueste Winter mit Skitagen (Standard). */
    data object Latest : SeasonFilter
    data class Season(val season: SkiSeason) : SeasonFilter
    data object All : SeasonFilter

    /** Der gemeinte Winter; null = alle Winter zusammen. */
    fun resolve(seasons: List<SkiSeason>): SkiSeason? = when (this) {
        Latest -> seasons.maxOrNull()
        is Season -> if (season in seasons) season else seasons.maxOrNull()
        All -> null
    }

    fun includes(date: Time, seasons: List<SkiSeason>, zone: ZoneId = ZoneId.systemDefault()): Boolean {
        val season = resolve(seasons) ?: return true
        return SkiSeason.containing(date, zone) == season
    }
}

/** Wie ein Skitag zu den anderen Tagen desselben Winters steht, nach Höhenmetern bergab (wie iOS 4.36). */
data class DayStanding(
    /** 1 = der Tag mit den meisten Höhenmetern. */
    val rank: Int,
    val count: Int,
    /** Abweichung vom Schnitt der anderen Tage, 0,2 = 20 % mehr. */
    val change: Double,
) {
    val text: String get() {
        val place = if (rank == 1) "Meiste Höhenmeter von $count Tagen" else "Rang $rank von $count Tagen"
        val percent = kotlin.math.round(kotlin.math.abs(change) * 100).toInt()
        if (kotlin.math.abs(change) < SIMILAR) return "$place · wie dein Schnitt"
        return "$place · " + if (change > 0) "$percent % über deinem Schnitt" else "$percent % unter deinem Schnitt"
    }

    companion object {
        /** So viele andere Tage braucht es, vorher sagt ein Rang nichts. */
        const val MIN_OTHERS = 2
        /** Kleinere Unterschiede zum Schnitt heißen „wie dein Schnitt“. */
        const val SIMILAR = 0.05

        /** [others]: Höhenmeter der anderen Tage. Tage ohne Abfahrt zählen nicht. */
        fun of(descent: Double, others: List<Double>): DayStanding? {
            val o = others.filter { it > 0 }
            if (descent <= 0 || o.size < MIN_OTHERS) return null
            return DayStanding(o.count { it > descent } + 1, o.size + 1, descent / (o.sum() / o.size) - 1)
        }
    }
}
