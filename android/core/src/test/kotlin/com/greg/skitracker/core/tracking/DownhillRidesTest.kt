package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Talfahrt mit der Bahn, Autofahrten und Tempo-Sprünge (wie `DownhillRidesTests.swift`). */
class DownhillRidesTest {
    private val t0 = 1_797_940_800.0
    private val resort get() = Fixtures.ischgl
    private val analyzer get() = DayAnalyzer(resortFor = { resort })

    /** 1 Punkt pro Sekunde entlang einer Linie, `offset` m seitlich versetzt. */
    private fun ride(line: List<GeoPoint>, high: Double, low: Double, speed: Double, start: Double, offset: (Double) -> Double = { 0.0 }): List<TrackPoint> {
        val projection = LocalProjection(line[0])
        val xy = line.map { projection.project(it) }
        val along = mutableListOf(0.0)
        for (i in 1 until xy.size) along += along.last() + hypot(xy[i].east - xy[i - 1].east, xy[i].north - xy[i - 1].north)
        val length = along.last()
        val out = mutableListOf<TrackPoint>()
        var s = 0.0
        var i = 0
        while (s <= length) {
            val k = max(1, along.indexOfFirst { it >= s }.takeIf { it >= 0 } ?: (along.size - 1))
            val f = (s - along[k - 1]) / max(along[k] - along[k - 1], 1e-9)
            val dx = xy[k].east - xy[k - 1].east
            val dy = xy[k].north - xy[k - 1].north
            val n = max(hypot(dx, dy), 1e-9)
            val o = offset(s)
            val p = projection.unproject(xy[k - 1].east + f * dx - dy / n * o, xy[k - 1].north + f * dy + dx / n * o)
            out += TrackPoint(start + i, p, high + (low - high) * s / length, speed, 8.0)
            s += speed; i++
        }
        return out
    }

    private fun stand(p: TrackPoint, seconds: Int) = (1..seconds).map { TrackPoint(p.timestamp + it, p.coordinate, p.altitude, 0.1, 8.0) }

    private val pardatsch get() = resort.lifts.first { it.name == "Pardatschgratbahn" }

    @Test fun gondolaDownIsALiftRideWithTheRightLift() {
        val lift = pardatsch
        val points = ride(lift.line.reversed(), 2613.0, 1352.0, 6.0, t0) { 10 * sin(it / 40) }
        val segments = analyzer.analyze(points).segments
        assertEquals(listOf(SegmentKind.LIFT), segments.map { it.kind })
        val s = segments.first()
        assertTrue(s.isDownhillRide)
        assertEquals(lift.groupKey, s.primaryKey)
        assertTrue(abs(s.rideElevation - 1261) < 60)
        assertTrue(DaySummary(segments).runs.isEmpty())
    }

    /** Kurzes Warten an der Bergstation verschmilzt sonst Abfahrt und Talfahrt. */
    @Test fun skiingToTheStationStaysARun() {
        val lift = pardatsch
        val top = lift.line.last()
        val first = GeoMath.destination(top, GeoMath.bearing(lift.line[0], top) + 60, 900.0)
        val points = ride(listOf(first, top), 2800.0, 2613.0, 12.0, t0).toMutableList()
        points += stand(points.last(), 60)
        points += ride(lift.line.reversed(), 2613.0, 1352.0, 6.0, points.last().timestamp + 1)
        val segments = analyzer.analyze(points).segments
        assertEquals(1, segments.count { it.kind == SegmentKind.RUN })
        assertEquals(1, segments.count { it.kind == SegmentKind.LIFT })
        assertTrue(segments.zipWithNext().all { (a, b) -> a.endIndex + 1 == b.startIndex })
        assertTrue(abs((segments.first { it.kind == SegmentKind.RUN }.descent) - 187) < 25)
    }

    /** Wer in Schwüngen neben der Trasse hinunterfährt, bleibt eine Abfahrt. */
    @Test fun skiingNearTheLiftLineIsStillARun() {
        val points = ride(pardatsch.line.reversed(), 2613.0, 1352.0, 12.0, t0) { 150 * sin(it / 200) }
        assertEquals(listOf(SegmentKind.RUN), analyzer.analyze(points).segments.map { it.kind })
    }

    @Test fun realDayHasNoDownhillRides() {
        val (_, points) = Fixtures.track("ischgl_real_day.skireplay")
        assertEquals(0, analyzer.analyze(points).segments.count { it.isDownhillRide })
    }

    @Test fun drivingUpTheValleyIsNoLift() {
        // 600 s mit 20 m/s leicht bergauf, Stand, Lift, Abfahrt, Stand
        val pts = mutableListOf<TrackPoint>()
        var t = t0; var lat = 46.98; var alt = 1300.0
        fun add(n: Int, speed: Double, climb: Double) = repeat(n) {
            t += 1; lat += speed / 111_195; alt += climb
            pts += TrackPoint(t, GeoPoint(lat, 10.31), alt, speed, 5.0)
        }
        add(600, 20.0, 0.5); add(200, 0.1, 0.0); add(400, 5.0, 2.0); add(300, 12.0, -2.5); add(60, 0.1, 0.0)
        val kinds = SegmentDetector.detect(pts).map { it.kind }
        assertEquals(1, kinds.count { it == SegmentKind.LIFT })
        assertEquals(SegmentKind.OTHER, kinds.first())
    }

    // MARK: Tempo

    private fun engine(speeds: List<Double>, accuracy: Double = 0.5): TrackingEngine {
        val engine = TrackingEngine()
        speeds.forEachIndexed { i, v ->
            val p = GeoPoint(46.98 + i * 15 / 111_195.0, 10.31)
            engine.process(SensorEvent.Location(LocationReading(t0 + i, p, 2000.0, 5.0, 5.0, v, accuracy)))
        }
        return engine
    }

    /** Ein falscher Wert über zwei Messungen ändert weder Höchsttempo noch Tacho. */
    @Test fun impossibleSpeedJumpIsIgnored() {
        val speeds = MutableList(40) { 15.0 }
        speeds[20] = 38.0; speeds[21] = 39.0
        val m = engine(speeds).metrics
        assertTrue(m.maxSpeed < 16)
        assertTrue(m.currentSpeed < 16)
    }

    @Test fun fastSkiersKeepTheirTopSpeed() {
        val speeds = (0..7).map { it * 4.0 } + List(5) { 30.0 }
        assertTrue(engine(speeds).metrics.maxSpeed > 29.9)
    }

    @Test fun gateFollowsALastingChange() {
        val gate = SpeedGate()
        fun accepts(t: Double, v: Double) = gate.accepts(SpeedGate.Sample(t0 + t, v, 0.4), TrackingTuning.standard)
        assertTrue(accepts(0.0, 2.0))
        assertFalse(accepts(1.0, 40.0))
        assertFalse(accepts(2.0, 40.0))
        assertTrue(accepts(3.0, 40.0))
        assertEquals(2, gate.rejectedCount)
    }

    /** Ohne GPS-Signal bleibt der Tacho nicht stehen. */
    @Test fun speedFadesWithoutNewFixes() {
        val e = engine(List(20) { 15.0 })
        for (s in 20..60) e.process(SensorEvent.Altitude(AltitudeReading(t0 + s, 0.0)))
        assertEquals(0.0, e.metrics.currentSpeed)
        assertTrue(e.metrics.maxSpeed > 14.9)
    }
}
