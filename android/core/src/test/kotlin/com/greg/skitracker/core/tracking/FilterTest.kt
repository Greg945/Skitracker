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
}
