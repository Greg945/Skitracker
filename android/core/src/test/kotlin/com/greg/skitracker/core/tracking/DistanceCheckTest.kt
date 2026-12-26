package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import java.util.Random
import kotlin.math.PI
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Strecke, wenn der GPS-Chip das Tempo zu niedrig meldet (Skateboard-Test am Redmi, 26.12.2026). */
class DistanceCheckTest {
    private val start = GeoPoint(46.98, 10.32)
    private val t0 = 1_800_000_000.0

    /** Spielt 10 min mit 1 Hz ab: [position] in m (Ost, Nord), [reported] = gemeldetes Tempo, Orte mit [noise] m Zittern. */
    private fun distance(noise: Double, position: (Double) -> Pair<Double, Double>, reported: (Double) -> Double): Double {
        val random = Random(3)
        val engine = TrackingEngine()
        for (s in 0..600) {
            val (e, n) = position(s.toDouble())
            val east = GeoMath.destination(start, 90.0, e + noise * random.nextGaussian())
            val c = GeoMath.destination(east, 0.0, n + noise * random.nextGaussian())
            engine.process(SensorEvent.Location(LocationReading(t0 + s, c, altitude = 2000.0, horizontalAccuracy = 5.0,
                verticalAccuracy = 4.0, speed = reported(s.toDouble()), speedAccuracy = 0.8)))
        }
        return engine.metrics.distance
    }

    @Test
    fun speedReportedTooLowIsCorrectedByTheStraightLine() {
        // 1800 m geradeaus, der Chip meldet 15 % zu wenig (1530 m)
        assertEquals(1740.0, distance(2.0, { 3.0 * it to 0.0 }, { 2.55 }), 70.0)
    }

    @Test
    fun correctSpeedStaysAsItIs() {
        // Schwünge: 12 m/s bergab, 8 m Ausschlag, 4 s je Schwungpaar
        val w = 2 * PI / 4
        val speed = { t: Double -> hypot(12.0, 8 * w * kotlin.math.cos(w * t)) }
        val driven = (1..600).sumOf { (speed(it - 1.0) + speed(it.toDouble())) / 2 }
        assertEquals(driven, distance(3.0, { 8 * sin(w * it) to -12.0 * it }, speed), driven * 0.002)
        // geradeaus mit richtigem Tempo und zitternden Orten
        assertEquals(7200.0, distance(3.0, { 12.0 * it to 0.0 }, { 12.0 }), 30.0)
    }

    @Test
    fun wanderingPositionWhileStandingAddsNothing() {
        assertEquals(0.0, distance(3.0, { 40 * sin(it / 60) to 0.1 * it }, { 0.0 }))
    }

    @Test
    fun aJumpOrGapStartsOver() {
        val check = DistanceCheck()
        check.add(0.0, start, 4.0, 0.0)
        check.add(20.0, start, 4.0, 50.0)
        check.reset()
        val far = GeoMath.destination(start, 90.0, 900.0)
        assertEquals(0.0, check.add(40.0, far, 4.0, 0.0))
        assertEquals(0.0, check.add(70.0, far, 4.0, 60.0))
        assertTrue(check.add(100.0, GeoMath.destination(far, 90.0, 80.0), 4.0, 60.0) > 10)
    }
}
