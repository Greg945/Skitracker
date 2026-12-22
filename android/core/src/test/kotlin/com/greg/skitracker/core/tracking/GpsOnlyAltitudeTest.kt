package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.sensors.SensorEvent
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Viele Android-Handys (z. B. Redmi Note 10 Pro) haben kein Barometer; dann kommt die Höhe nur aus GPS.
 * Spielt jedes Replay ohne Barometer-Ereignisse: Abschnitte müssen stimmen. Live zählt das verrauschte Replay-GPS
 * etwas zu viel (wie iOS: < 25 %), die nachträgliche Höhenprüfung glättet auf < 20 % (iOS `replayWithBlockedBarometer`).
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
            val result = DayAnalyzer().analyze(engine.drainPoints())
            val summary = DaySummary(result.segments)
            val corrected = result.correctedElevation
            println("$file gps-only live ${m.ascent}/${m.descent}, corrected $corrected, expected ${expected.ascent}/${expected.descent}")
            assertEquals(AltitudeSource.GPS, m.altitudeSource)
            assertTrue(abs(m.descent / expected.descent - 1) < 0.25, "$file live descent")
            assertTrue(corrected != null, "$file corrected")
            assertTrue(abs(corrected.second / expected.descent - 1) < 0.2, "$file corrected descent")
            assertTrue(abs(corrected.first / expected.ascent - 1) < 0.2, "$file corrected ascent")
            assertEquals(expected.runs, summary.runs.size, "$file runs")
            assertEquals(expected.lifts, summary.lifts.size, "$file lifts")
        }
    }
}
