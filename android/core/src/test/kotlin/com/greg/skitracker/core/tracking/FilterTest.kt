package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Rückweg nach einem falschen Ort und Tempo-Glättung nach Genauigkeit (wie die neuen Fälle in `FilterTests.swift`, iOS 4.11). */
class FilterTest {
    private val t0 = 1_800_000_000.0
    private val base = GeoPoint(47.0, 10.3)
    private fun fix(s: Double, north: Double = 0.0, speed: Double? = null) = LocationReading(
        t0 + s, GeoMath.destination(base, 0.0, north), altitude = 2000.0, horizontalAccuracy = 5.0, verticalAccuracy = 5.0,
        speed = speed, speedAccuracy = speed?.let { 0.5 },
    )

    @Test fun recoversFromAWrongLocation() {
        val f = LocationFilter()
        val tuning = TrackingTuning()
        f.accept(fix(0.0, north = 5000.0), tuning)
        assertEquals(LocationFilter.Rejection.JUMP, f.accept(fix(1.0), tuning))
        assertEquals(LocationFilter.Rejection.JUMP, f.accept(fix(2.0, north = 10.0), tuning))
        assertNull(f.accept(fix(3.0, north = 20.0), tuning))
        assertTrue(f.movedAfterJump)
        assertNull(f.accept(fix(4.0, north = 30.0), tuning))
        assertTrue(!f.movedAfterJump)
    }

    /** Bei dauernd schlechtem Empfang zählt der grobe Ort, aber nur mit verlässlichem Tempo und nur, wenn kein besserer kommt (iOS 4.67). */
    @Test fun coarseFixesCountOnlyWhenNothingBetterCame() {
        val f = LocationFilter()
        fun accept(s: Double, north: Double, acc: Double, speed: Double? = 10.0) =
            f.accept(fix(s, north, speed).copy(horizontalAccuracy = acc), TrackingTuning.standard)
        assertNull(accept(0.0, 0.0, 5.0))
        assertEquals(LocationFilter.Rejection.ACCURACY, accept(1.0, 10.0, 40.0))
        assertEquals(LocationFilter.Rejection.ACCURACY, accept(4.0, 40.0, 40.0, speed = null))   // WLAN-Ort ohne Tempo
        assertEquals(LocationFilter.Rejection.ACCURACY, accept(5.0, 50.0, 80.0))                 // zu grob
        assertNull(accept(6.0, 60.0, 40.0))
        assertEquals(LocationFilter.Rejection.ACCURACY, accept(7.0, 70.0, 40.0))
    }

    @Test fun confirmedJumpAddsNoDistance() {
        val engine = TrackingEngine()
        for (s in 0 until 30) engine.process(SensorEvent.Location(fix(s.toDouble(), north = 5000.0, speed = 0.1)))
        for (s in 30 until 60) engine.process(SensorEvent.Location(fix(s.toDouble(), north = (s - 30) * 10.0, speed = 10.0)))
        assertTrue(engine.metrics.distance > 200, "${engine.metrics.distance}")
        assertTrue(engine.metrics.distance < 320, "${engine.metrics.distance}")
    }

    @Test fun accurateSpeedShowsAtOnceAndPoorSpeedIsAveraged() {
        fun current(accuracy: Double): Double {
            val e = SpeedEstimator()
            for (s in 0 until 10) e.add(10.0, accuracy, t0 + s, TrackingTuning())
            e.add(14.0, accuracy, t0 + 10, TrackingTuning())
            return e.current
        }
        assertTrue(current(0.3) > 13.7)
        assertTrue(current(1.8) in 11.5..13.0, "${current(1.8)}")
    }

    /** Ein Funkloch zählt mindestens die Luftlinie und nie viel mehr (iOS 4.44). */
    @kotlin.test.Test fun distanceInGapsStaysNearTheStraightLine() {
        fun eq(a: Double, b: Double) = kotlin.test.assertEquals(a, b, 1e-9)
        eq(20.0, GapDistance.limited(20.0, 12.0, 1.0))        // kurze Schritte: Tempo × Zeit gilt
        eq(600.0, GapDistance.limited(1200.0, 400.0, 60.0))   // schnell hinein und hinaus, dazwischen angehalten
        eq(400.0, GapDistance.limited(60.0, 400.0, 60.0))     // langsam hinein und hinaus, dazwischen gefahren
        eq(600.0, GapDistance.limited(600.0, 5000.0, 60.0))   // falscher Ort: 5 km in 60 s
        eq(840.0, GapDistance.afterLongGap(840.0, 140.0))
        eq(0.0, GapDistance.afterLongGap(60.0, 1800.0))       // Zittern in der Hütte
        eq(0.0, GapDistance.afterLongGap(20_000.0, 140.0))
    }

    @kotlin.test.Test fun engineBridgesALongGap() {
        val engine = TrackingEngine()
        val start = com.greg.skitracker.core.domain.GeoPoint(46.98, 10.32)
        fun fix(s: Int) = com.greg.skitracker.core.sensors.SensorEvent.Location(com.greg.skitracker.core.sensors.LocationReading(
            1_800_000_000.0 + s, com.greg.skitracker.core.geo.GeoMath.destination(start, 90.0, s * 10.0), 2300.0, 5.0, 5.0, 10.0, 0.5))
        for (s in 0..30) engine.process(fix(s))
        val before = engine.metrics.distance
        for (s in 180..190) engine.process(fix(s))   // 150 s ohne GPS
        kotlin.test.assertTrue(kotlin.math.abs(engine.metrics.distance - before - 1600) < 40)
        kotlin.test.assertTrue(kotlin.math.abs(engine.metrics.averageMovingSpeed - 10) < 0.2)   // der Schnitt springt nicht
    }
}
