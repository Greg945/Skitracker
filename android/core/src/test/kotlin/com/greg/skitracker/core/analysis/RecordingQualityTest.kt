package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.SegmentDetector
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class RecordingQualityTest {
    /** Lift, Abfahrt mit 15 m/s, Stand: ein Punkt pro Sekunde, 5 m genau. */
    private fun day(): List<TrackPoint> {
        val pts = mutableListOf<TrackPoint>()
        var t = 1_797_940_800.0; var lat = 46.98; var alt = 1400.0
        fun add(n: Int, speed: Double, climb: Double) = repeat(n) {
            t += 1; lat += speed / 111_195; alt += climb
            pts += TrackPoint(t, GeoPoint(lat, 10.31), alt, speed, 5.0)
        }
        add(300, 5.0, 2.0); add(200, 15.0, -2.5); add(60, 0.1, 0.0)
        return pts
    }

    @Test fun steadyRecordingIsGood() {
        val p = day()
        val q = RecordingQuality(p, SegmentDetector.detect(p))
        assertEquals(p.size, q.fixes)
        assertEquals(5.0, q.horizontal?.median)
        assertTrue(q.gaps.isEmpty())
        assertEquals(1.0, q.runCoverage)
        assertEquals(RecordingQuality.Rating.GOOD, q.rating)
        assertEquals(50, q.speedBins.maxByOrNull { it.seconds }?.from)   // 54 km/h → Stufe 50
    }

    @Test fun missingFixesInARunAreAGap() {
        val p = day().toMutableList()
        val run = SegmentDetector.detect(p).first { it.kind == SegmentKind.RUN }
        repeat(30) { p.removeAt(run.startIndex + 40) }
        val gap = RecordingQuality(p, SegmentDetector.detect(p)).gaps.first()
        assertEquals(SegmentKind.RUN, gap.kind)
        assertTrue(abs(gap.duration - 31) < 0.01)
        assertTrue(abs(gap.distance - 31 * 15) < 5)
    }

    @Test fun exportsHaveOneRowPerPointAndSegment() {
        val p = day()
        val s = SegmentDetector.detect(p)
        fun rows(e: DayExport) = e.data(p, s).decodeToString().split("\n").filter { it.isNotEmpty() }
        assertEquals(p.size + 1, rows(DayExport.POINTS).size)
        assertEquals(s.size + 1, rows(DayExport.SEGMENTS).size)
        assertEquals(1, rows(DayExport.POINTS).map { r -> r.count { it == ',' } }.toSet().size)
        assertEquals(p.size, rows(DayExport.GPX).count { it.startsWith("<trkpt") })
    }
}
