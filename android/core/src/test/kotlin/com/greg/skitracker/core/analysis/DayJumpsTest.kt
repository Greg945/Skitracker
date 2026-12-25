package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.PointMotion
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class DayJumpsTest {
    private val t0 = 1_797_940_800.0

    private fun points(jumps: Map<Int, Double>, motion: Boolean = true) = (0 until 60).map { i ->
        TrackPoint(t0 + i, GeoPoint(47.0, 10.3 + i * 1e-4), 2000.0 - i, 10.0, 5.0,
            motion = if (motion) PointMotion(yawRate = 0.0, maxG = 2.0, airtime = jumps[i] ?: 0.0) else null)
    }

    private fun run(range: IntRange) = Segment(SegmentKind.RUN, t0 + range.first, t0 + range.last, range.first, range.last)

    @Test
    fun listsJumpsWithTheirRun() {
        // 35 liegt zwischen den Abfahrten (Lift) und zählt nicht
        val jumps = DayJumps.of(listOf(run(0..25), run(40..55)), points(mapOf(5 to 0.4, 20 to 0.7, 35 to 0.9, 45 to 0.5, 50 to 0.7)))
        assertEquals(listOf(0, 0, 1, 1), jumps.entries.map { it.run })
        assertEquals(listOf(20, 50, 45), jumps.longest(3).map { it.jump.index })
        assertEquals(2.3, jumps.totalAirtime, 1e-9)
    }

    @Test
    fun landingBetweenTwoRunsCountsOnce() {
        assertEquals(1, DayJumps.of(listOf(run(0..25), run(26..50)), points(mapOf(26 to 0.5))).entries.size)
    }

    @Test
    fun nothingWithoutSensorsOrRuns() {
        assertTrue(DayJumps.of(listOf(run(0..25)), points(mapOf(5 to 0.4), motion = false)).isEmpty)
        assertTrue(DayJumps.of(emptyList(), points(mapOf(5 to 0.4))).isEmpty)
    }
}
