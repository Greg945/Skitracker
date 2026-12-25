package com.greg.skitracker.core.safety

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.sensors.LocationReading
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class FallRecoveryTest {
    private val at = GeoPoint(46.98, 10.31)
    private fun r(t: Double, dLat: Double, speed: Double) =
        LocationReading(timestamp = t, coordinate = GeoPoint(46.98 + dLat, 10.31), altitude = 2000.0, horizontalAccuracy = 5.0, verticalAccuracy = 5.0, speed = speed)

    @Test fun ridingOnWithdrawsTheAlert() {
        val d = FallDetector()
        val alert = FallDetector.Alert(0.0, at, 12.0)
        assertFalse(d.hasRecovered(alert, r(1.0, 0.0005, 6.0)))   // 55 m: noch zu nah
        assertFalse(d.hasRecovered(alert, r(2.0, 0.0011, 6.0)))   // 120 m, Beginn
        assertFalse(d.hasRecovered(alert, r(5.0, 0.0013, 6.0)))
        assertTrue(d.hasRecovered(alert, r(7.0, 0.0015, 6.0)))    // 5 s schnell und weit weg
        // Langsam (Bergrettung trägt ab) zählt nicht
        val e = FallDetector()
        for (t in 0..20) assertFalse(e.hasRecovered(alert, r(t.toDouble(), 0.002, 2.0)))
    }

    /** Im Liegen springen einzelne GPS-Werte; wer wirklich weiterfährt, bewegt sich mehrmals hintereinander (iOS 4.21). */
    @Test fun fallSurvivesSingleGPSGlitches() {
        fun alerts(moving: Set<Int>): Int {
            val d = FallDetector()
            return (0 until 80).count { s ->
                val v = if (s < 10) 14.0 else if (s == 10) 6.0 else if (s in moving) 3.0 else 0.2
                d.process(LocationReading(1_800_000_000.0 + s, at, 2000.0, 5.0, speed = v)) != null
            }
        }
        kotlin.test.assertEquals(1, alerts(setOf(20, 31, 32, 44)))
        kotlin.test.assertEquals(0, alerts(setOf(25, 26, 27)))
    }

    /** Wer auf dem Handy liegt, schirmt das GPS ab: grobe Orte oder gar keine mehr (iOS 4.79). */
    @Test fun alertsWithPoorOrLostGPSAfterTheFall() {
        val t0 = 1_800_000_000.0
        fun reading(s: Int, speed: Double, where: GeoPoint = at, accuracy: Double = 5.0) =
            LocationReading(t0 + s, where, 2000.0, accuracy, speed = speed, speedAccuracy = 0.5)
        fun fall() = FallDetector().apply {
            for (s in 0 until 10) process(reading(s, 14.0))
            process(reading(10, 0.2))
        }
        fun height(s: Int, h: Double) = com.greg.skitracker.core.sensors.AltitudeReading(t0 + s, h)
        val coarse = fall(); val lost = fall(); val riding = fall()
        val seconds = 11 until 80
        kotlin.test.assertEquals(1, seconds.count { s ->
            coarse.process(reading(s, 1.5, com.greg.skitracker.core.geo.GeoMath.destination(at, s * 50.0, 30.0), 45.0)) != null
        })
        kotlin.test.assertEquals(1, seconds.count { lost.process(height(it, 0.0)) != null })
        // Im Funkloch weitergefahren
        kotlin.test.assertEquals(0, seconds.count { riding.process(height(it, if (it < 25) 0.0 else (25 - it) * 3.0)) != null })
    }

    /** Wer nach einem Sturz nicht antwortet, soll für die Crew sichtbar bleiben (iOS 4.41). */
    @Test fun openFallAlertKeepsTheDayRunning() {
        val now = 1_800_000_000.0
        assertTrue(com.greg.skitracker.core.session.TrackingSession.mayEndAutomatically(null, now))
        assertFalse(com.greg.skitracker.core.session.TrackingSession.mayEndAutomatically(now - 5 * 3600, now))
        assertTrue(com.greg.skitracker.core.session.TrackingSession.mayEndAutomatically(now - 13 * 3600, now))
    }

    /** Grobe Ortungen im Liegen ersetzen die Sturzstelle nicht (iOS 4.42). */
    @Test fun fallPlacePrefersPreciseFixes() {
        val t = 1_800_000_000.0
        val other = com.greg.skitracker.core.domain.GeoPoint(46.981, 10.32)
        val alert = FallDetector.Alert(t, at, 14.0)
        fun fix(after: Double, accuracy: Double) = LocationReading(t + after, other, 2300.0, accuracy, 8.0, speed = 0.0)
        kotlin.test.assertEquals(at, alert.place(null))
        kotlin.test.assertEquals(at, alert.place(fix(600.0, 100.0)))
        kotlin.test.assertEquals(at, alert.place(fix(-5.0, 5.0)))
        kotlin.test.assertEquals(other, alert.place(fix(600.0, 8.0)))
    }
}
