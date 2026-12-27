package com.greg.skitracker.core.sensors

import com.greg.skitracker.core.domain.GeoPoint
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Sensor-Labor und Replay-Diagnose (wie `SensorAccuracyTests.swift`). */
class SensorLabTest {
    @Test fun seriesStatsAndWindow() {
        val s = SensorSeries(2)
        for (i in 0 until 1000) s.append(i / 100.0, listOf(i.toDouble(), if (i == 500) Double.NaN else 1.0))
        assertEquals(1000, s.count)
        assertEquals(0.0 to 999.0, s.stats[0].range)
        assertEquals(999, s.stats[1].count, "NaN zählt nicht")
        assertTrue(abs((s.rate ?: 0.0) - 100) < 0.5)
        val w = s.window(0, 2.0, 1000)
        assertTrue(w.size in 200..201)
        assertTrue(abs(w.first().t - 8) <= 0.011)
    }

    @Test fun windowDecimationKeepsSpikes() {
        val s = SensorSeries(1)
        for (i in 0 until 10_000) s.append(i / 100.0, listOf(if (i == 4_321) 50.0 else 0.0))
        val w = s.window(0, 100.0, 200)
        assertTrue(w.size <= 200)
        assertTrue(w.any { it.v == 50.0 }, "Stoß muss sichtbar bleiben")
        assertTrue(w.zipWithNext().all { (a, b) -> a.t < b.t })
    }

    @Test fun seriesDropsOldestHalfAtCapacity() {
        val s = SensorSeries(1, capacity = 100)
        for (i in 0..100) s.append(i.toDouble(), listOf(i.toDouble()))
        assertEquals(51, s.count)
        assertEquals(50, s.dropped)
        assertEquals(50.0, s.firstTime)
        assertEquals(listOf(100.0), s.latest)
    }

    @Test fun csvHasHeaderAndRows() {
        val s = SensorSeries(2)
        s.append(0.0, listOf(1.5, Double.NaN))
        s.append(0.01, listOf(2.0, 3.0))
        val lines = s.csv(LabSensor.PRESSURE.channels, 1_765_000_000.0).trimEnd().split("\n")
        assertEquals(4, lines.size)
        assertEquals("# Skitracker Sensor-Labor, Start 2025-12-06T05:46:40Z", lines[0])
        assertEquals("Zeit (s);Luftdruck (hPa);Höhe relativ (m)", lines[1])
        assertEquals("0.0000;1.500;", lines[2])
        assertEquals("0.0100;2.000;3.000", lines[3])
    }

    @Test fun everyLabSensorHasChannels() {
        assertTrue(LabSensor.entries.all { s -> s.channels.any { it.charted } })
    }

    @Test fun inclinometer() {
        assertTrue(assertNotNull(Inclinometer.slopeDegrees(0.0, 0.0, -9.81)) < 0.01)
        assertEquals(45.0, assertNotNull(Inclinometer.slopeDegrees(0.0, -6.937, -6.937)), 0.01)
        assertEquals(100.0, Inclinometer.percent(45.0), 0.01)
        // Drehung des Handys auf dem Hang ändert den Winkel nicht.
        assertEquals(45.0, assertNotNull(Inclinometer.slopeDegrees(-4.905, -4.905, -6.937)), 0.01)
        assertEquals(listOf(Inclinometer.Rating.BLUE, Inclinometer.Rating.RED, Inclinometer.Rating.BLACK), listOf(20.0, 35.0, 60.0).map(Inclinometer::rating))
        assertNull(Inclinometer.slopeDegrees(0.0, 0.0, 0.0))
    }

    @Test fun rawStatsIgnoreJumpsAndNoise() {
        fun fix(t: Double, lat: Double, accuracy: Double = 5.0, speed: Double = 10.0) =
            SensorEvent.Location(LocationReading(t, GeoPoint(lat, 10.3), horizontalAccuracy = accuracy, speed = speed, speedAccuracy = 0.5))
        fun height(t: Double, h: Double) = SensorEvent.Altitude(AltitudeReading(t, h))
        val events = listOf(fix(0.0, 47.0), fix(1.0, 47.0001), fix(2.0, 47.1), fix(3.0, 47.2, accuracy = 80.0, speed = 40.0),
            height(0.0, 0.0), height(1.0, 0.5), height(2.0, -3.0), height(3.0, 2.0))
        val s = events.fold(RawSensorStats()) { acc, e -> acc + e }
        assertEquals(4, s.locationCount)
        assertEquals(11.1, s.distance, 0.2)   // der Sprung zählt nicht
        assertEquals(10.0, s.maxSpeed)
        assertEquals(3.0, s.elapsed)
        assertEquals(3.0, s.descent)
        assertEquals(5.0, s.ascent)
    }
}
