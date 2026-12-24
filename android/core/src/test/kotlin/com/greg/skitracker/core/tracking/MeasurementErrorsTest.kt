package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import kotlinx.serialization.json.Json
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Messfehler, die Höhe oder Tempo eines ganzen Tages verfälschen (Gegenstück zu `MeasurementErrorTests.swift`). */
class MeasurementErrorsTest {
    private val t0 = 1_800_000_000.0

    /** Lift 600 s (+500 m), Abfahrt 400 s (−500 m), wiederholt. */
    private fun profile(t: Double): Double {
        val c = t % 1000
        return if (c < 600) 2000 + 500 * c / 600 else 2500 - 500 * (c - 600) / 400
    }

    /** 1 Hz GPS mit Rauschen 0,8 · [accuracy]; Barometer relativ zur Höhe bei [barometerZero] (null = keins). */
    private fun events(from: Int, to: Int, accuracy: Double, reported: Double? = accuracy, barometerZero: Double? = null): List<SensorEvent> {
        val noise = VerticalEstimatorTest.Noise(1UL)
        return (from..to).flatMap { i ->
            val t = i.toDouble()
            listOfNotNull(
                barometerZero?.let { SensorEvent.Altitude(AltitudeReading(t0 + t, profile(t) - it + 0.1 * noise.gauss())) },
                SensorEvent.Location(
                    LocationReading(
                        t0 + t + 0.5, GeoPoint(47 + t * 3e-5, 10.3), altitude = profile(t + 0.5) + 0.8 * accuracy * noise.gauss(),
                        horizontalAccuracy = 5.0, verticalAccuracy = reported, speed = 5.0, speedAccuracy = 0.5,
                    ),
                ),
            )
        }
    }

    private fun worstError(engine: TrackingEngine, events: List<SensorEvent>, skip: Double = 0.0): Double {
        val start = events.first().timestamp
        var worst = 0.0
        for (e in events) {
            engine.process(e)
            if (e.timestamp - start >= skip) worst = maxOf(worst, abs(engine.metrics.currentAltitude!! - profile(e.timestamp - t0)))
        }
        return worst
    }

    // Ungenaue GPS-Höhe ohne Barometer

    @Test
    fun poorVerticalAccuracyStillCountsElevation() {
        for ((accuracy, reported) in listOf(8.5 to 8.5, 12.0 to 12.0, 20.0 to 20.0, 12.0 to null)) {
            val engine = TrackingEngine()
            for (e in events(0, 4000, accuracy, reported)) engine.process(e)
            val m = engine.metrics
            val day = DayAnalyzer().analyze(engine.drainPoints())
            println("vAcc $reported: live ${m.ascent}/${m.descent}, nach dem Tag ${day.correctedElevation}")
            assertTrue(abs(m.ascent - 2000) < 300, "vAcc $reported: ${m.ascent}")
            assertTrue(abs(m.descent - 2000) < 300, "vAcc $reported: ${m.descent}")
            assertTrue(abs(assertNotNull(day.correctedElevation).second - 2000) < 200)
            assertEquals(4, day.segments.count { it.kind == SegmentKind.LIFT })
            assertEquals(4, day.segments.count { it.kind == SegmentKind.RUN })
        }
    }

    @Test
    fun altitudeDoesNotFreezeWhenAccuracyGetsWorse() {
        val engine = TrackingEngine()
        for (e in events(0, 300, 5.0)) engine.process(e)
        val worst = worstError(engine, events(301, 4000, 9.0))
        println("nach genauem Beginn höchstens $worst m daneben")
        assertTrue(worst < 40, "$worst m")
    }

    // Neustart der App während der Aufnahme

    @Test
    fun restartDuringTheDayDoesNotCountTheBarometerReset() {
        val before = TrackingEngine()
        for (e in events(0, 1550, 5.0, barometerZero = 2000.0)) before.process(e)
        val json = Json { ignoreUnknownKeys = true }
        for (gap in listOf(5, 60, 400)) {
            val engine = json.decodeFromString(TrackingEngine.serializer(), json.encodeToString(TrackingEngine.serializer(), before))
            engine.barometerRestarted()
            val restart = 1550 + gap
            val later = events(restart, 4000, 5.0, barometerZero = profile(restart.toDouble()))
            val worst = worstError(engine, later, skip = 15.0)
            val m = engine.metrics
            // Wahrheit nach der Lücke
            var up = 0.0
            var down = 0.0
            for (t in restart until 4000) { val d = profile(t + 1.0) - profile(t.toDouble()); if (d > 0) up += d else down -= d }
            println("Lücke $gap s: höchstens $worst m daneben, +${m.ascent - before.metrics.ascent}/$up, -${m.descent - before.metrics.descent}/$down")
            assertTrue(worst < 15, "Lücke $gap s: $worst m")
            assertTrue(abs(m.ascent - before.metrics.ascent - up) < 40)
            assertTrue(abs(m.descent - before.metrics.descent - down) < 40)
            assertTrue(m.maxAltitude!! in 2485.0..2515.0 && m.minAltitude!! in 1985.0..2015.0, "${m.minAltitude}–${m.maxAltitude}")
        }
    }

    // Höchster Punkt

    @Test
    fun badFirstFixDoesNotSetTheHighestPoint() {
        for (barometer in listOf(null, 2000.0)) for (reported in listOf(5.0, 30.0)) {
            val engine = TrackingEngine()
            events(0, 3000, 5.0, barometerZero = barometer).forEachIndexed { i, e ->
                val first = i < 2 && e is SensorEvent.Location
                engine.process(if (first) SensorEvent.Location((e as SensorEvent.Location).reading.copy(altitude = 2620.0, verticalAccuracy = reported)) else e)
            }
            val m = engine.metrics
            assertTrue(m.maxAltitude!! in 2485.0..2515.0, "Barometer $barometer, vAcc $reported: ${m.maxAltitude}")
            assertTrue(m.minAltitude!! in 1980.0..2015.0, "Barometer $barometer, vAcc $reported: ${m.minAltitude}")
        }
    }

    // Tempo ohne verlässliches Doppler-Signal

    private fun ride(noiseMeters: Double, speedAccuracy: (Int) -> Double?): TrackingEngine {
        val noise = VerticalEstimatorTest.Noise(5UL)
        val engine = TrackingEngine()
        for (i in 0..3600) {
            engine.process(
                SensorEvent.Location(
                    LocationReading(
                        t0 + i, GeoPoint(47 + (i * 10 + noiseMeters * noise.gauss()) / 111_195, 10.3 + noiseMeters * noise.gauss() / 75_900),
                        altitude = 2000.0, horizontalAccuracy = 8.0, verticalAccuracy = 5.0, speed = 10 + 0.3 * noise.gauss(), speedAccuracy = speedAccuracy(i),
                    ),
                ),
            )
        }
        return engine
    }

    @Test
    fun positionNoiseDoesNotSetTopSpeed() {
        // jede zweite Minute ohne verlässliches Tempo
        val engine = ride(6.0) { if (it / 60 % 2 == 0) 0.5 else 3.0 }
        val fastestPoint = engine.drainPoints().drop(10).maxOf { it.speed }
        println("Höchsttempo ${engine.metrics.maxSpeed}, schnellster Punkt $fastestPoint, Strecke ${engine.metrics.distance}")
        assertTrue(engine.metrics.maxSpeed in 9.5..11.0, "${engine.metrics.maxSpeed}")
        assertTrue(fastestPoint < 14, "$fastestPoint")
        assertTrue(abs(engine.metrics.distance / 36_000 - 1) < 0.03, "${engine.metrics.distance}")
    }

    @Test
    fun phoneWithoutSpeedAccuracyStillHasTopSpeed() {
        val engine = ride(3.0) { null }
        println("ohne Doppler: Höchsttempo ${engine.metrics.maxSpeed}, Strecke ${engine.metrics.distance}")
        assertTrue(engine.metrics.maxSpeed in 9.0..13.0, "${engine.metrics.maxSpeed}")
        assertTrue(abs(engine.metrics.distance / 36_000 - 1) < 0.03, "${engine.metrics.distance}")
    }
}
