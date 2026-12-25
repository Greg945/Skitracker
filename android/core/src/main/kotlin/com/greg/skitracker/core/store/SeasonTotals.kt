package com.greg.skitracker.core.store

import com.greg.skitracker.core.analysis.DayInput
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.analysis.WaitTimes
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.TrackingMode

/**
 * Summen, Rekorde, Pisten-Sammlung und Wartezeiten über alle Skitage (wie `SeasonTotals.swift`).
 * Einmal berechnet, von „Berg“ und „Saison“ genutzt. Testtage (Gehen) zählen nicht.
 */
class SeasonTotals(
    val days: Int,
    val runs: Int,
    val lifts: Int,
    val distance: Double,
    val descent: Double,
    val records: RecordBook,
    val collection: PisteCollection?,
    val waits: WaitTimes,
    /** Eingaben je Skitag (für Pisten- und Liftstatistik). */
    val inputs: List<DayInput>,
) {
    /** Mit den Pisten des laufenden Skitags (Abfahrten je Piste), siehe [PisteCollection.adding]. */
    fun addingToday(counts: Map<String, Int>): SeasonTotals =
        if (counts.isEmpty()) this else SeasonTotals(days, runs, lifts, distance, descent, records, collection?.adding(counts), waits, inputs)

    companion object {
        /**
         * [include]: welche Tage Summen, Rekorde und Wartezeiten zählen (z. B. ein Winter). Der Pisten-Fortschritt
         * zählt immer über alle Tage.
         */
        fun compute(store: DayStore, resort: Resort?, include: (DayRecord) -> Boolean = { true }): SeasonTotals {
            var days = 0
            var runs = 0
            var lifts = 0
            var distance = 0.0
            var descent = 0.0
            val inputs = mutableListOf<DayInput>()
            val everything = mutableListOf<DayInput>()
            for (day in store.allDays().filter { !it.isActive }) {
                if (day.mode != TrackingMode.SKI) continue
                val segments = store.segments(day)
                val input = DayInput(day.id, day.startDate, segments, day.maxAltitude, day.descent)
                everything += input
                if (!include(day)) continue
                val summary = DaySummary(segments)
                days++
                runs += summary.runs.size
                lifts += summary.lifts.size
                distance += day.distance
                descent += day.descent
                inputs += input
            }
            val records = RecordBook(inputs)
            return SeasonTotals(
                days, runs, lifts, distance, descent, records,
                resort?.let { PisteCollection(it, if (everything.size == inputs.size) records else RecordBook(everything)) }, WaitTimes(inputs), inputs,
            )
        }
    }
}
