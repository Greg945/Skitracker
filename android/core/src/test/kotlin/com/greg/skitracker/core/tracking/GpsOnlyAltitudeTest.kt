package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.sensors.SensorEvent
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Viele Android-Handys (z. B. Redmi Note 10 Pro) haben kein Barometer; dann kommt die Höhe nur aus GPS.
 * Spielt jedes Replay ohne Barometer-Ereignisse: Abschnitte und Höhenmeter müssen trotzdem stimmen.
 */
class GpsOnlyAltitudeTest {
    @Test
    fun replaysWithoutBarometerKeepDailyElevation() {
        for (file in Fixtures.replays) {
            val log = Fixtures.replay(file)
            val expected = log.header.expected ?: continue
            val engine = TrackingEngine()
            for (e in log.entries) {
                val ev = e.event
                if (ev is SensorEvent.Altitude || ev is SensorEvent.AbsoluteAltitude) continue
                engine.process(ev)
            }
            val m = engine.metrics
            val summary = DaySummary(SegmentDetector.detect(engine.drainPoints()))
            println("$file gps-only descent ${m.descent} / ${expected.descent}, ascent ${m.ascent} / ${expected.ascent}")
            assertTrue(abs(m.descent / expected.descent - 1) < 0.05, "$file descent")
            assertTrue(abs(m.ascent / expected.ascent - 1) < 0.05, "$file ascent")
            assertEquals(expected.runs, summary.runs.size, "$file runs")
            assertEquals(expected.lifts, summary.lifts.size, "$file lifts")
        }
    }
}
