package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.matching.ElementMatch
import com.greg.skitracker.core.tracking.Segment
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Wie `SkiTripTests.swift`. */
class SkiTripTest {
    private val zone = ZoneId.of("Europe/Vienna")
    private var n = 0
    private fun day(month: Int, day: Int, hour: Int = 9): Pair<String, Double> =
        "d${n++}" to ZonedDateTime.of(if (month == 12) 2026 else 2027, month, day, hour, 0, 0, 0, zone).toEpochSecond().toDouble()

    @Test fun daysCloseTogetherFormATrip() {
        val days = listOf(day(12, 21), day(12, 22), day(12, 24), day(12, 27), day(1, 10))
        val trips = SkiTrip.all(days.shuffled(), zone)
        assertEquals(1, trips.size)
        assertEquals(days.take(4).map { it.first }, trips[0].dayIDs)
        assertEquals(7, trips[0].calendarDays(zone))
    }

    @Test fun singleDaysAndWeeklySkiingAreNoTrip() {
        assertTrue(SkiTrip.all(listOf(day(1, 3), day(1, 10), day(1, 17)), zone).isEmpty())
        assertTrue(SkiTrip.all(listOf(day(1, 3), day(1, 3, hour = 14)), zone).isEmpty())
    }

    @Test fun newestTripComesFirstAndKeepsItsID() {
        val a = listOf(day(1, 3), day(1, 4)); val b = listOf(day(2, 7), day(2, 8))
        assertEquals(listOf(b[0].first, a[0].first), SkiTrip.all(a + b, zone).map { it.id })
        assertEquals(b[0].first, SkiTrip.all(a + b + listOf(day(2, 9)), zone).first().id)
    }

    @Test fun summaryAddsUpAndFindsNewPistes() {
        val segments = listOf(
            Segment(SegmentKind.LIFT, 0.0, 300.0, 0, 30, distance = 1000.0, ascent = 400.0),
            Segment(SegmentKind.RUN, 300.0, 600.0, 30, 60, distance = 900.0, descent = 400.0,
                matches = listOf(ElementMatch("piste:7", "w1", 30, 60, 900.0))),
        )
        val inputs = listOf("a", "b").mapIndexed { i, id -> DayInput(id, i * 86_400.0, segments, 2500.0, 500.0) }
        val s = TripSummary(inputs, emptyMap(), mapOf("a" to 12.0, "b" to 20.0), setOf("piste:1"))
        assertEquals(1000.0, s.descent)
        assertEquals(20.0, s.topSpeed)
        assertEquals(2, s.runs)
        assertEquals(mapOf("piste:7" to 2), s.pistes.toMap())
        assertEquals(setOf("piste:7"), s.newPistes)
        assertTrue(abs(SegmentKind.entries.sumOf { s.share(it) } - 1) < 1e-9)
    }
}
