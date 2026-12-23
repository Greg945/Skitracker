package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** Wie `SeasonTests.swift`. */
class SeasonTest {
    private val zone = ZoneId.of("Europe/Vienna")
    private fun date(y: Int, m: Int, d: Int) = ZonedDateTime.of(y, m, d, 12, 0, 0, 0, zone).toEpochSecond().toDouble()

    @Test fun winterRunsFromJulyToJune() {
        assertEquals("2026/27", SkiSeason.containing(date(2026, 12, 23), zone).name)
        assertEquals("2026/27", SkiSeason.containing(date(2027, 4, 30), zone).name)
        assertEquals(2026, SkiSeason.containing(date(2027, 6, 30), zone).startYear)
        assertEquals(2027, SkiSeason.containing(date(2027, 7, 1), zone).startYear)
        assertEquals("2099/00", SkiSeason(2099).name)
    }

    @Test fun filterPicksTheRightDays() {
        val days = listOf(date(2025, 1, 5), date(2025, 3, 1), date(2026, 12, 20))
        val seasons = SkiSeason.all(days, zone)
        assertEquals(listOf(2026, 2024), seasons.map { it.startYear })
        assertEquals(1, days.count { SeasonFilter.Latest.includes(it, seasons, zone) })
        assertEquals(2, days.count { SeasonFilter.Season(SkiSeason(2024)).includes(it, seasons, zone) })
        assertEquals(3, days.count { SeasonFilter.All.includes(it, seasons, zone) })
        assertEquals(2026, SeasonFilter.Season(SkiSeason(2020)).resolve(seasons)?.startYear)
        assertNull(SeasonFilter.Latest.resolve(emptyList()))
    }

    @Test fun dayRecordUsesTheDescentOfTheDay() {
        val run = Segment(SegmentKind.RUN, 0.0, 60.0, 0, 1, descent = 2835.0)
        val book = RecordBook(listOf(DayInput("a", 0.0, listOf(run), null, descent = 2889.0)))
        assertEquals(2889.0, book.entry(RecordBook.Entry.Kind.MOST_DESCENT_DAY)?.value)
        assertEquals(2889.0, book.totalDescent)
        assertEquals(2835.0, book.entry(RecordBook.Entry.Kind.BIGGEST_RUN_DESCENT)?.value)
        val old = RecordBook(listOf(DayInput("a", 0.0, listOf(run), null)))
        assertEquals(2835.0, old.entry(RecordBook.Entry.Kind.MOST_DESCENT_DAY)?.value)
    }
}
