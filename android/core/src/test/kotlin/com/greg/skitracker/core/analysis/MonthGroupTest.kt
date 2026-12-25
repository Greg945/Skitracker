package com.greg.skitracker.core.analysis

import java.time.LocalDateTime
import java.time.YearMonth
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class MonthGroupTest {
    private val zone = ZoneId.of("Europe/Vienna")

    private fun date(year: Int, month: Int, day: Int, hour: Int = 9) =
        LocalDateTime.of(year, month, day, hour, 0).atZone(zone).toEpochSecond().toDouble()

    @Test
    fun groupsByMonthAndKeepsTheOrder() {
        val days = listOf(date(2027, 1, 17), date(2027, 1, 1, 0), date(2026, 12, 31, 23), date(2026, 12, 5), date(2026, 1, 9))
        val groups = MonthGroup.groups(days, zone) { it }
        assertEquals(listOf(2, 2, 1), groups.map { it.items.size })   // Jänner 2026 und 2027 sind verschiedene Monate
        assertEquals(days, groups.flatMap { it.items })
        assertEquals(YearMonth.of(2027, 1), groups[0].month)
        assertEquals(3, groups.map { it.month }.toSet().size)
    }

    @Test
    fun emptyListHasNoGroups() {
        assertTrue(MonthGroup.groups(emptyList<Double>(), zone) { it }.isEmpty())
    }
}
