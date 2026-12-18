package com.greg.skitracker.core.matching

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Wie iOS MapMatcherTests / ElementPickerTests. */
class MapMatcherTest {
    private val r get() = Fixtures.ischgl

    @Test
    fun ischglPackageLoads() {
        assertTrue(r.manifest.name.contains("Ischgl"))
        assertTrue(r.pistes.count { !it.isArea } > 250)
        assertTrue(r.lifts.size >= 40)
        assertTrue(r.lifts.any { it.name == "Idjochbahn" && it.kind == LiftKind.CHAIR_LIFT })
        val silvretta = r.lifts.filter { it.name?.startsWith("Silvrettabahn") == true }
        assertEquals(1, silvretta.map { it.groupKey }.toSet().size)
        assertEquals("A1 Silvrettabahn", r.titleForGroup(silvretta[0].groupKey))
        assertTrue(r.manifest.contains(GeoPoint(46.985, 10.31)))
    }

    @Test
    fun pointsOnALiftMatchThatLift() {
        val lift = r.lifts.first { it.name == "Idjochbahn" }
        val a = lift.line.first()
        val b = lift.line.last()
        val points = (0..100).map { i ->
            val f = i / 100.0
            TrackPoint(f * 400, GeoPoint(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f),
                2300 + 460 * f, 5.0, 5.0)
        }
        val matches = MapMatcher.lifts(r).match(points, 0..points.size - 1)
        assertEquals(listOf(lift.groupKey), matches.map { it.key })
    }

    @Test
    fun realDayMatchesTruth() {
        val log = Fixtures.replay("ischgl_real_day.skireplay")
        val (_, points) = Fixtures.track("ischgl_real_day.skireplay")
        val result = DayAnalyzer(resortFor = { r }).analyze(points)
        assertEquals("ischgl", result.resortID)
        val truthRuns = log.truth.filter { it.kind == SegmentKind.RUN }
        val truthLifts = log.truth.filter { it.kind == SegmentKind.LIFT }
        val runs = result.segments.filter { it.kind == SegmentKind.RUN }
        val lifts = result.segments.filter { it.kind == SegmentKind.LIFT }
        assertEquals(truthRuns.size, runs.size)
        assertEquals(truthLifts.size, lifts.size)
        for ((t, lift) in truthLifts.zip(lifts)) assertEquals(t.keys?.first(), lift.primaryKey)
        for ((t, run) in truthRuns.zip(runs)) {
            val found = (run.matches ?: emptyList()).mapNotNull { it.key }
            assertTrue(found.containsAll(t.keys ?: emptyList()), "soll ${t.keys} ist $found")
            val extra = (run.matches ?: emptyList()).filter { !(t.keys ?: emptyList()).contains(it.key ?: "") }
            assertTrue(extra.all { it.distance < 250 })
        }
        assertEquals(2, DaySummary(result.segments).pisteCounts["piste:11"])
    }

    @Test
    fun pickerFindsLiftNearItsLine() {
        val lift = r.lifts.first { it.name == "Idjochbahn" }
        val mid = lift.line[lift.line.size / 2]
        val sel = ElementPicker(r).pick(mid, 30.0)
        assertNotNull(sel)
        assertTrue(sel is MapSelection.LiftSelection)
    }
}
