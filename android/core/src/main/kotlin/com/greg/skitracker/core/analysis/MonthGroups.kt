package com.greg.skitracker.core.analysis

import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId

/** Skitage nach Monaten, damit die Liste nach einem langen Winter überschaubar bleibt. Reihenfolge wie übergeben. */
data class MonthGroup<T>(val month: YearMonth, val items: List<T>) {
    companion object {
        /** [date] in Unix-Sekunden. */
        fun <T> groups(items: List<T>, zone: ZoneId = ZoneId.systemDefault(), date: (T) -> Double): List<MonthGroup<T>> {
            val out = ArrayList<Pair<YearMonth, MutableList<T>>>()
            for (item in items) {
                val month = YearMonth.from(Instant.ofEpochMilli((date(item) * 1000).toLong()).atZone(zone))
                if (out.lastOrNull()?.first == month) out.last().second += item else out += month to mutableListOf(item)
            }
            return out.map { MonthGroup(it.first, it.second) }
        }
    }
}
