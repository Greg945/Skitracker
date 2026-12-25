package com.greg.skitracker.core.map

import com.greg.skitracker.core.analysis.MotionTechnique
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.PointMotion
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Sprünge auf der Karte: nur bei einer Abfahrt und nur ihre eigenen; der ganze Tag zeigt nur die Spitze (wie iOS 4.6). */
class MapTrackPartsTest {
    private val start = 1_797_940_800.0
    private fun track(jumpsAt: List<Int>, highlight: IntRange?, n: Int = 20): MapTrack {
        val points = (0 until n).map { i ->
            TrackPoint(start + i, GeoPoint(47.0 + i * 1e-4, 10.3), 2000.0 - i, 10.0, 5.0,
                motion = PointMotion(yawRate = if (i % 2 == 0) 0.6 else -0.6, maxG = 1.5, airtime = if (i in jumpsAt) 0.6 else 0.0))
        }
        return MapTrack(points, listOf(Segment(SegmentKind.RUN, start, start + n - 1, 0, n - 1)), highlight = highlight, heatmap = highlight != null)
    }

    @Test fun onlyJumpsOfTheRun() {
        val t = track(listOf(3, 12, 18), 0..15)
        assertEquals(listOf(t.points[3].coordinate, t.points[12].coordinate), t.parts().jumps.map { it.coordinate })
    }

    @Test fun wholeDayShowsNoJumps() {
        val t = track(listOf(3, 19), null)
        assertTrue(t.parts().jumps.isEmpty())
        assertNull(t.parts().fastest)   // Spitze nur, wenn die Karte sie kennt
    }

    /** Karte des ganzen Tages: genau eine Marke, die Spitze. Ein verworfener Ausreißer darüber wird nicht markiert. */
    @Test fun wholeDayMarksTopSpeed() {
        val base = track(listOf(3), null)
        val points = base.points.mapIndexed { i, p -> p.copy(speed = when (i) { in 5..7 -> 20.0; in 12..14 -> 45.0; else -> 10.0 }) }
        val t = base.copy(points = points, topSpeed = 20.0)
        assertEquals(6, t.parts().fastest)
        assertEquals(MapTrack.speedLabel(20.0), t.label(6))
        assertTrue(t.parts().jumps.isEmpty())
    }

    /** Der Punkt nach dem Ende trägt die Flugzeit der letzten Sekunde: gehört noch zur Abfahrt. */
    @Test fun landingAtTheEndBelongsToTheRun() {
        val t = track(listOf(16, 18), 0..15)
        assertEquals(1, t.parts().jumps.size)
        val run = Segment(SegmentKind.RUN, start, start + 15, 0, 15)
        val m = MotionTechnique.analyze(run, t.points)
        assertTrue(m != null && m.jumps.map { it.index } == listOf(16))
        assertNull(MotionTechnique.analyze(Segment(SegmentKind.RUN, start, start + 15, 0, 20), t.points))
    }
}
