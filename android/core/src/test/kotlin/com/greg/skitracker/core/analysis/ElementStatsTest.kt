package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.matching.ElementMatch
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.Segment
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Bestzeit und Durchschnitte einer Piste nur aus Fahrten über fast die ganze Piste. */
class ElementStatsTest {
    private val t0 = 1_768_638_600.0
    private val resort = Fixtures.ischgl

    private fun fullLength(ref: String) = PisteProfile.fullLength(resort.pistes.filter { it.groupKey == "piste:$ref" })

    private fun ride(minute: Int, distance: Double, duration: Double) = Segment(
        SegmentKind.RUN, t0 + minute * 60, t0 + minute * 60 + duration, 0, 1, distance = distance, maxSpeed = 15.0,
        matches = listOf(ElementMatch("piste:63", null, 0, 1, distance, duration, 15.0)),
    )

    private fun stats(vararg rides: Segment) = ElementStats("piste:63", listOf(DayInput("d", t0, rides.toList(), null)), fullLength("63"))

    /** Redmi, 26.12.2026: Piste 63 zeigte „Bestzeit 0:11 min“, gefahren waren davon nur 122 m. */
    @Test
    fun aShortPieceAloneIsNoBestTime() {
        val s = stats(ride(0, 122.0, 11.0))
        assertEquals(1, s.count)
        assertEquals(122.0, s.totalDistance)
        assertNull(s.fastestTime)
        assertNull(s.averageTime)
        assertNull(s.fastestAverage)
        assertNotNull(s.topSpeed)
    }

    @Test
    fun onlyNearlyCompleteRidesCount() {
        val s = stats(ride(0, 122.0, 11.0), ride(20, 300.0, 30.0), ride(40, 2650.0, 300.0), ride(60, 2300.0, 280.0), ride(80, 1900.0, 100.0))
        assertEquals(280.0, s.fastestTime?.duration)
        assertEquals(290.0, s.averageTime)
    }

    @Test
    fun fullLengthFollowsConnectedWaysButNotTheSumOfVariants() {
        assertTrue(abs(fullLength("63")!! - 2700) < 100, "${fullLength("63")}")
        assertTrue(fullLength("22")!! > 2300, "${fullLength("22")}")   // zwei lange Wege hintereinander
        assertTrue(fullLength("1")!! < 6000, "${fullLength("1")}")     // 29 Wege, zusammen 8,6 km
        assertNull(PisteProfile.fullLength(emptyList()))
    }

    /** Ganz gefahrene Pisten eines Skitags behalten ihre Bestzeit. */
    @Test
    fun completeRidesOfARealDayKeepTheirBestTime() {
        val (_, points) = Fixtures.track("ischgl_real_day.skireplay")
        val day = DayInput("real", t0, DayAnalyzer(resortFor = { resort }).analyze(points).segments, null)
        fun best(ref: String) = ElementStats("piste:$ref", listOf(day), fullLength(ref)).fastestTime
        for (ref in listOf("4", "11", "12a", "13")) assertNotNull(best(ref), ref)
        for (ref in listOf("8", "24", "63")) assertNull(best(ref), ref)
    }
}
