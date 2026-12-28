package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.replay.PoorReception
import com.greg.skitracker.core.replay.ReplayLog
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Unmögliche Orte, Tempo- und Höhenwerte zählen nicht, normale GPS-Daten bleiben alle (Gegenstück zu `ImplausibleGPSTests.swift`). */
class ImplausibleGpsTest {
    private data class Day(val engine: TrackingEngine, val points: List<TrackPoint>, val result: DayAnalyzer.Result) {
        val m get() = engine.metrics
        val elevation get() = result.correctedElevation ?: (m.ascent to m.descent)
        val summary get() = DaySummary(result.segments)
    }

    private fun day(log: ReplayLog, barometer: Boolean, change: (SensorEvent) -> SensorEvent = { it }): Day {
        val engine = TrackingEngine(TrackingTuning.standard.let { it.copy(vertical = it.vertical.copy(usesBarometer = barometer)) })
        for (e in log.entries) engine.process(change(e.event))
        val points = engine.drainPoints()
        return Day(engine, points, DayAnalyzer().analyze(points))
    }

    private val files = listOf("ischgl_synthetic_day.skireplay", "ischgl_real_day.skireplay")

    /** Mitte der zweiten Abfahrt. */
    private fun middleOfRun(log: ReplayLog): Double {
        val i = log.truth.indices.filter { log.truth[it].kind == SegmentKind.RUN }[1]
        return log.header.startDate + (log.truth[i].offset + log.truth[i + 1].offset) / 2
    }

    private fun locations(from: Double, duration: Double, change: (LocationReading, Double) -> LocationReading): (SensorEvent) -> SensorEvent = { e ->
        val t = e.timestamp - from
        if (e is SensorEvent.Location && t >= 0 && t < duration) SensorEvent.Location(change(e.reading, t)) else e
    }

    @Test fun positionJumpsStayOffTheTrack() {
        for (file in files) for ((distance, duration) in listOf(300.0 to 1.0, 3000.0 to 10.0)) {
            val log = Fixtures.replay(file)
            val truth = log.entries.mapNotNull { (it.event as? SensorEvent.Location)?.reading }.associate { it.timestamp to it.coordinate }
            val clean = day(log, false)
            val d = day(log, false, locations(middleOfRun(log), duration) { r, _ -> r.copy(coordinate = GeoMath.destination(r.coordinate, 90.0, distance)) })
            assertTrue(d.points.all { GeoMath.distance(it.coordinate, truth.getValue(it.timestamp)) < 1 }, "$file $distance m")
            assertTrue(abs(d.m.distance / clean.m.distance - 1) < 0.005, "$file: ${d.m.distance} statt ${clean.m.distance}")
            assertEquals(clean.summary.runs.size, d.summary.runs.size)
            assertEquals(clean.summary.lifts.size, d.summary.lifts.size)
        }
    }

    /** Bleibt der Ort länger falsch, gilt er irgendwann, aber der Weg hin und zurück zählt nicht und zurück geht es sofort. */
    @Test fun longWrongLocationAddsNoDistance() {
        val log = Fixtures.replay(files[0])
        val at = middleOfRun(log)
        val clean = day(log, false)
        val d = day(log, false, locations(at, 60.0) { r, _ -> r.copy(coordinate = GeoMath.destination(r.coordinate, 90.0, 3000.0)) })
        assertTrue(abs(d.m.distance - clean.m.distance) < 150, "${d.m.distance} statt ${clean.m.distance}")
        assertTrue(d.points.any { it.timestamp - at in 60.0..63.0 })
    }

    @Test fun wrongSpeedSetsNoRecord() {
        val cases = mapOf<String, (LocationReading, Double) -> LocationReading>(
            "252 km/h" to { r, _ -> r.copy(speed = 70.0) },
            "144 km/h" to { r, _ -> r.copy(speed = 40.0) },
        )
        for (file in files) for ((name, change) in cases) {
            val log = Fixtures.replay(file)
            val clean = day(log, false)
            val d = day(log, false, locations(middleOfRun(log), 8.0, change))
            assertTrue(abs(d.m.maxSpeed - clean.m.maxSpeed) < 0.3, "$file $name: ${d.m.maxSpeed * 3.6}")
            assertTrue(abs(d.summary.runs.maxOf { it.maxSpeed } - clean.summary.runs.maxOf { it.maxSpeed }) < 0.3)
            assertTrue(d.engine.rejectedSpeedCount >= 4)
        }
    }

    @Test fun altitudeJumpsAddNoElevation() {
        for (file in files) for (barometer in listOf(true, false)) for (duration in listOf(5.0, 30.0, 90.0)) {
            val log = Fixtures.replay(file)
            val clean = day(log, barometer)
            val d = day(log, barometer, locations(middleOfRun(log), duration) { r, _ -> r.copy(altitude = r.altitude?.plus(200)) })
            val name = "$file, Barometer $barometer, $duration s"
            assertTrue(abs(d.m.ascent - clean.m.ascent) < 20 && abs(d.m.descent - clean.m.descent) < 60, "$name live: ${d.m.ascent}/${d.m.descent}")
            assertTrue(abs(d.elevation.first - clean.elevation.first) < 20 && abs(d.elevation.second - clean.elevation.second) < 20, "$name: ${d.elevation}")
            assertTrue(abs(d.m.maxAltitude!! - clean.m.maxAltitude!!) < 3)
        }
    }

    /** Springt die GPS-Höhe kurz vor dem höchsten Punkt, bleibt der höchste Punkt des Tages richtig. */
    @Test fun altitudeJumpAtTheTopSetsNoHighestPoint() {
        val log = Fixtures.replay(files[0])
        val clean = day(log, false)
        val top = clean.points.maxBy { it.altitude }.timestamp
        val d = day(log, false, locations(top - 15, 30.0) { r, _ -> r.copy(altitude = r.altitude?.plus(200)) })
        assertTrue(abs(d.m.maxAltitude!! - clean.m.maxAltitude!!) < 25, "${d.m.maxAltitude} statt ${clean.m.maxAltitude}")
    }

    @Test fun barometerJumpsAddNoElevation() {
        for (file in files) for (duration in listOf(1.0, 30.0, 1e9)) {
            val log = Fixtures.replay(file)
            val at = middleOfRun(log)
            val clean = day(log, true)
            val d = day(log, true) { e ->
                if (e is SensorEvent.Altitude && e.timestamp >= at && e.timestamp - at < duration) {
                    SensorEvent.Altitude(e.reading.copy(relativeAltitude = e.reading.relativeAltitude + 60))
                } else e
            }
            assertTrue(abs(d.m.ascent - clean.m.ascent) < 5 && abs(d.m.descent - clean.m.descent) < 20, "$file $duration s: ${d.m.ascent}/${d.m.descent}")
        }
    }

    @Test fun jumpWithoutReturnStaysInTheDay() {
        val times = List(40) { it.toDouble() }
        val values = List(40) { if (it < 20) 2000.0 else 2200.0 }
        assertEquals(values, VerticalReanalysis.withoutJumps(values, times, List(40) { 5.0 }, VerticalTuning()))
    }

    // Normale Daten

    /** Schnelle, steile Fahrt mit bis zu 130 km/h, 14 m/s Sinken, Schwüngen und harten Bremsungen: Nichts fällt weg. */
    @Test fun fastSkiingIsKept() {
        for (seed in 1UL..20UL) {
            val noise = VerticalEstimatorTest.Noise(seed)
            val engine = TrackingEngine()
            val old = TrackingEngine(TrackingTuning(vertical = VerticalTuning(maxVerticalSpeed = 1e9)))
            var p = GeoPoint(46.98, 10.31)
            var altitude = 2800.0
            var v = 0.0
            var top = 0.0
            var east = 0.0
            var north = 0.0
            for (i in 0 until 240) {
                val phase = i % 60
                val next = when {
                    phase < 8 -> v + 4.5
                    phase < 40 -> 36.0
                    phase < 43 -> max(0.0, v - 14.0)   // Notbremsung oder Sturz
                    else -> v
                }
                val mean = (v + next) / 2
                v = min(next, 36.0)
                top = max(top, v)
                p = GeoMath.destination(p, 180 + 50 * sin(i / 2.0), mean)
                altitude -= mean * 0.39
                // Fehler wandert wie beim echten Empfang
                east = east * 0.95 + noise.gauss()
                north = north * 0.95 + noise.gauss()
                val seen = GeoMath.destination(GeoMath.destination(p, 0.0, north), 90.0, east)
                val fix = LocationReading(1_800_000_000.0 + i, seen, altitude + 3 * noise.gauss(), 5.0, 5.0, max(0.0, v + 0.3 * noise.gauss()), 0.5)
                engine.process(SensorEvent.Location(fix))
                old.process(SensorEvent.Location(fix))
            }
            assertEquals(0, engine.metrics.rejectedCount, "Orte, $seed")
            assertEquals(0, engine.rejectedSpeedCount, "Tempo, $seed")
            assertTrue(abs(engine.metrics.maxSpeed - top) < 1, "${engine.metrics.maxSpeed} statt $top")
            assertEquals(old.metrics.descent, engine.metrics.descent, 1e-9)
        }
    }

    /** Auch bei schlechtem Empfang fällt nur weg, was vorher schon wegfiel: Die neuen Prüfungen treffen höchstens 1 von 1000 Punkten. */
    @Test fun poorReceptionLosesNoExtraData() {
        val off = TrackingTuning(maxHops = 0, establishedFixes = Int.MAX_VALUE, dopplerCheckTolerance = 1e9)
        for (file in files + "ischgl_hard_day.skireplay") for (level in listOf(null) + PoorReception.levels) {
            val log = Fixtures.replay(file).let { level?.apply(it, 1) ?: it }
            val new = TrackingEngine()
            val old = TrackingEngine(off)
            for (e in log.entries) { new.process(e.event); old.process(e.event) }
            println("$file ${level?.title}: Orte ${old.metrics.rejectedCount} -> ${new.metrics.rejectedCount}, Tempo ${old.rejectedSpeedCount} -> ${new.rejectedSpeedCount}, Punkte ${new.metrics.pointCount}")
            assertTrue(new.metrics.rejectedCount - old.metrics.rejectedCount <= 3, "$file ${level?.title}")
            assertTrue(new.rejectedSpeedCount - old.rejectedSpeedCount <= new.metrics.pointCount / 1000, "$file ${level?.title}")
            assertTrue(abs(new.metrics.maxSpeed - old.metrics.maxSpeed) < 0.1)
        }
    }
}
