package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.SegmentKind
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SegmentComparisonTest {
    private fun segment(kind: SegmentKind, from: Double, to: Double) = Segment(kind = kind, start = from, end = to, startIndex = 0, endIndex = 1)

    @Test
    fun sameRidesAreNoChange() {
        val old = listOf(segment(SegmentKind.LIFT, 0.0, 300.0), segment(SegmentKind.PAUSE, 300.0, 400.0), segment(SegmentKind.RUN, 400.0, 700.0))
        assertTrue(SegmentComparison.changes(old, old).isEmpty())
        // Etwas andere Grenzen und eine andere Pause zählen nicht
        val new = listOf(segment(SegmentKind.LIFT, 10.0, 320.0), segment(SegmentKind.QUEUE, 320.0, 390.0), segment(SegmentKind.RUN, 390.0, 690.0))
        assertTrue(SegmentComparison.changes(old, new).isEmpty())
    }

    @Test
    fun splitRunIsOneLessAndTwoMore() {
        val new = listOf(segment(SegmentKind.RUN, 0.0, 290.0), segment(SegmentKind.PAUSE, 290.0, 310.0), segment(SegmentKind.RUN, 310.0, 600.0))
        val changes = SegmentComparison.changes(listOf(segment(SegmentKind.RUN, 0.0, 600.0)), new)
        assertEquals(1, changes.count { !it.isAdded })
        assertEquals(2, changes.count { it.isAdded })
    }

    @Test
    fun otherKindIsAChange() {
        val changes = SegmentComparison.changes(listOf(segment(SegmentKind.RUN, 0.0, 300.0)), listOf(segment(SegmentKind.LIFT, 0.0, 300.0)))
        assertEquals(setOf(true, false), changes.map { it.isAdded }.toSet())
    }
}
