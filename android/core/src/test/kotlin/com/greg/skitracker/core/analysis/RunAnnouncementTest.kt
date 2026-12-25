package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.domain.SegmentKind
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class RunAnnouncementTest {
    private val t0 = 1_800_000_000.0

    private fun segment(kind: SegmentKind, from: Double, to: Double, distance: Double = 0.0, down: Double = 0.0, up: Double = 0.0, max: Double = 5.0) =
        Segment(kind, t0 + from, t0 + to, from.toInt(), to.toInt(), distance = distance, ascent = up, descent = down, maxSpeed = max)

    @Test
    fun announcesTheRunBeforeTheLift() {
        val first = segment(SegmentKind.RUN, 0.0, 300.0, distance = 4230.0, down = 618.0, max = 18.0)
        val lift = segment(SegmentKind.LIFT, 300.0, 700.0, up = 600.0)
        val a = assertNotNull(RunAnnouncement.latest(listOf(first, lift)))
        assertEquals(t0, a.start)
        assertEquals("Abfahrt 1: 4,2 Kilometer, 620 Höhenmeter, Spitze 65 Kilometer pro Stunde.", a.text)

        val second = segment(SegmentKind.RUN, 700.0, 900.0, distance = 780.0, down = 150.0, max = 20.0)
        val b = assertNotNull(RunAnnouncement.latest(listOf(first, lift, second, segment(SegmentKind.LIFT, 900.0, 1000.0, up = 80.0))))
        assertEquals("Abfahrt 2: 800 Meter, 150 Höhenmeter, Spitze 72 Kilometer pro Stunde. Deine schnellste heute.", b.text)
    }

    /** Kurzbefehl: Wer gerade fährt, bekommt die Abfahrt davor (iOS 4.38). */
    @Test
    fun lastFinishedRunSkipsTheCurrentOne() {
        val first = segment(SegmentKind.RUN, 0.0, 300.0, distance = 4230.0, down = 618.0, max = 18.0)
        val lift = segment(SegmentKind.LIFT, 300.0, 700.0, up = 600.0)
        val current = segment(SegmentKind.RUN, 700.0, 760.0, distance = 500.0, down = 90.0, max = 22.0)
        val text = "Abfahrt 1: 4,2 Kilometer, 620 Höhenmeter, Spitze 65 Kilometer pro Stunde."
        assertEquals(text, RunAnnouncement.lastFinished(listOf(first, lift)))
        assertEquals(text, RunAnnouncement.lastFinished(listOf(first, lift, current)))
        assertNull(RunAnnouncement.lastFinished(listOf(current)))
        assertNull(RunAnnouncement.lastFinished(emptyList()))
    }

    @Test
    fun staysQuietWhenThereIsNothingNew() {
        val run = segment(SegmentKind.RUN, 0.0, 300.0, distance = 4230.0, down = 618.0, max = 18.0)
        val lift = segment(SegmentKind.LIFT, 300.0, 700.0, up = 600.0)
        assertNull(RunAnnouncement.latest(listOf(run)))
        assertNull(RunAnnouncement.latest(listOf(run, lift, segment(SegmentKind.WALK, 700.0, 760.0), segment(SegmentKind.LIFT, 760.0, 1000.0, up = 200.0))))
        assertNull(RunAnnouncement.latest(listOf(run, segment(SegmentKind.LIFT, 300.0, 700.0, down = 600.0))))   // Bahn ins Tal
        assertNull(RunAnnouncement.latest(listOf(segment(SegmentKind.RUN, 0.0, 30.0, distance = 90.0, down = 12.0), lift)))
    }
}
