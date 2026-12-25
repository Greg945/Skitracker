package com.greg.skitracker.core.matching

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.routing.SkiNetwork
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** „Auf welcher Piste bin ich gerade?“ entlang einer echten Piste. */
class CurrentPisteTest {
    private val matcher = MapMatcher.livePistes(Fixtures.ischgl)
    private val points = SkiNetwork.densify(Fixtures.ischgl.pistes.filter { it.groupKey == "piste:40" && !it.isArea }.maxBy { it.length }.line, null, 10.0)
        .take(80).mapIndexed { i, (p, _) -> TrackPoint(i.toDouble(), p, 2500.0, 10.0, 5.0) }
    private val last = points.lastIndex

    private fun segment(kind: SegmentKind, range: IntRange) =
        Segment(kind = kind, start = range.first.toDouble(), end = range.last.toDouble(), startIndex = range.first, endIndex = range.last)

    @Test
    fun knowsThePisteDuringAndAfterTheRun() {
        assertEquals("piste:40", matcher.currentPiste(points, listOf(segment(SegmentKind.RUN, 0..last))))
        assertEquals("piste:40", matcher.currentPiste(points, listOf(segment(SegmentKind.RUN, 0..last - 10), segment(SegmentKind.PAUSE, last - 9..last))))
    }

    @Test
    fun saysNothingInTheLiftOrTooEarly() {
        assertNull(matcher.currentPiste(points, listOf(segment(SegmentKind.RUN, 0..last - 10), segment(SegmentKind.LIFT, last - 9..last))))
        assertNull(matcher.currentPiste(points, listOf(segment(SegmentKind.RUN, 0..5))))
        assertNull(matcher.currentPiste(points, emptyList()))
        // Abschnitte, die nicht zu den Punkten passen
        assertNull(matcher.currentPiste(points.take(20), listOf(segment(SegmentKind.RUN, 0..last))))
    }
}
