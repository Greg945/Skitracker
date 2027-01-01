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

    /** Fährt die Trasse bergauf und bleibt an den genannten Stellen (Anteil der Strecke) stehen. */
    private fun rideUp(lift: com.greg.skitracker.core.domain.Lift, stopsAt: List<Double>, seconds: Int): List<TrackPoint> {
        val up = ride(lift.line, 2000.0, 2500.0, 5.0, t0)
        val points = mutableListOf<TrackPoint>()
        var delay = 0.0
        for ((i, p0) in up.withIndex()) {
            val p = p0.copy(timestamp = p0.timestamp + delay)
            points += p
            if (stopsAt.any { (it * up.size).toInt() == i }) {
                points += stand(p, seconds)
                delay += seconds
            }
        }
        return points
    }

    @Test fun liftStandingStillOnTheWayIsOneRide() {
        val lift = resort.lifts.filter { it.kind == com.greg.skitracker.core.domain.LiftKind.CHAIR_LIFT }.maxBy { it.length }
        val points = rideUp(lift, listOf(0.3, 0.7), 150)
        assertEquals(3, SegmentDetector.detect(points).count { it.kind == SegmentKind.LIFT })
        val result = analyzer.analyze(points)
        assertEquals(listOf(SegmentKind.LIFT), result.segments.map { it.kind })
        assertEquals(lift.groupKey, result.segments.first().primaryKey)
        assertEquals(0.0, com.greg.skitracker.core.analysis.WaitTimes(listOf(com.greg.skitracker.core.analysis.DayInput("d", t0, result.segments, null))).total)
    }

    /** Schlechter Empfang: Die Höhe bleibt mitten im Lift stehen oder fällt sogar. Der Ort zeigt, dass es eine Fahrt ist (iOS 4.67). */
    @Test fun liftWithWrongAltitudeOnTheWayIsOneRide() {
        val lift = resort.lifts.filter { it.kind == com.greg.skitracker.core.domain.LiftKind.CHAIR_LIFT }.maxBy { it.length }
        for (change in listOf(0.0, -80.0)) {
            val up = ride(lift.line, 2000.0, 2500.0, 5.0, t0)
            val points = up.mapIndexed { i, p ->
                val f = i.toDouble() / (up.size - 1)
                p.copy(altitude = if (f < 0.4) 2000 + 500 * f else if (f < 0.6) 2200 + change * (f - 0.4) / 0.2 else 2200 + change + 500 * (f - 0.6))
            }
            assertTrue(SegmentDetector.detect(points).size > 1)
            assertEquals(listOf(SegmentKind.LIFT), analyzer.analyze(points).segments.map { it.kind }, "$change")
        }
    }

    /** Steigt der Lift zu flach oder reißt das Tempo aus, sieht die Fahrt aus wie Gehen oder Autofahren. Die Trasse entscheidet (iOS 4.68). */
    @Test fun rideAlongALiftLineIsALift() {
        val lift = resort.lifts.filter { it.kind == com.greg.skitracker.core.domain.LiftKind.CHAIR_LIFT }.maxBy { it.length }
        for (outlier in listOf(false, true)) {
            val points = ride(lift.line, 2000.0, 2000 + lift.length / 5 * (if (outlier) 1.0 else 0.25), 5.0, t0)
                .mapIndexed { i, p -> if (outlier && i in 100..103) p.copy(speed = 17.0) else p }
            assertEquals(listOf(if (outlier) SegmentKind.OTHER else SegmentKind.WALK), SegmentDetector.detect(points).map { it.kind })
            assertEquals(listOf(SegmentKind.LIFT), analyzer.analyze(points).segments.map { it.kind })
        }
    }

    /** Eine Schlange, die alle 60 s 15 m vorrückt, ist ein einziges Anstehen; die Mittagspause neben der Station gehört nicht dazu (iOS 4.78). */
    @Test fun movingQueueCountsAsOneWait() {
        val lift = resort.lifts.filter { it.kind == com.greg.skitracker.core.domain.LiftKind.CHAIR_LIFT }.maxBy { it.length }
        val base = lift.line[0]
        val back = GeoMath.bearing(base, lift.line[1]) + 180
        fun at(meters: Double) = GeoMath.destination(base, back, meters)
        fun MutableList<TrackPoint>.standAt(p: GeoPoint, seconds: Int) { addAll(stand(last().copy(coordinate = p), seconds)) }
        val arrival = ride(listOf(at(1500.0), at(75.0)), 2300.0, 2000.0, 12.0, t0)
        val queue = arrival.toMutableList()
        for (step in 0 until 5) {
            queue.standAt(at(75 - step * 15.0), 60)
            queue += ride(listOf(at(75 - step * 15.0), at(60 - step * 15.0)), 2000.0, 2000.0, 1.2, queue.last().timestamp + 1)
        }
        queue.standAt(base, 60)
        val wait = queue.last().timestamp - arrival.last().timestamp
        queue += ride(lift.line, 2000.0, 2500.0, 5.0, queue.last().timestamp + 1)
        val segments = SegmentDetector.detect(queue)
        assertEquals(listOf(SegmentKind.RUN, SegmentKind.QUEUE, SegmentKind.LIFT), segments.map { it.kind })
        assertTrue(abs(segments[1].duration - wait) < 20, "${segments[1].duration} $wait")

        val lunch = arrival.toMutableList()
        lunch.standAt(at(40.0), 900)
        lunch += ride(listOf(at(40.0), base), 2000.0, 2000.0, 1.3, lunch.last().timestamp + 1)
        lunch.standAt(base, 60)
        lunch += ride(lift.line, 2000.0, 2500.0, 5.0, lunch.last().timestamp + 1)
        assertTrue((SegmentDetector.detect(lunch).firstOrNull { it.kind == SegmentKind.QUEUE }?.duration ?: 0.0) < 90)
    }

    /** Zwei Strecken bergauf mit 120 m dazwischen, weit weg von jedem Lift der Karte. */
    private fun twoClimbs(turn: Double, speed: Double, change: Double): List<TrackPoint> {
        val a = GeoPoint(47.5, 11.5)
        val b = GeoMath.destination(a, 40.0, 800.0)
        val c = GeoMath.destination(b, 40.0, 120.0)
        val d = GeoMath.destination(c, 40.0 + turn, 800.0)
        val points = ride(listOf(a, b), 1500.0, 1700.0, 5.0, t0).toMutableList()
        points += ride(listOf(b, c), 1700.0, 1700 + change, speed, points.last().timestamp + 1)
        points += ride(listOf(c, d), 1700 + change, 1900 + change, 5.0, points.last().timestamp + 1)
        return points
    }

    /** Kennt die Karte den Lift nicht, zählt: geradeaus und gleich schnell weiter ist eine Fahrt, sonst sind es zwei (5.07). */
    @Test fun unknownLiftWithWrongAltitudeIsOneRide() {
        fun lifts(points: List<TrackPoint>) = DayAnalyzer().analyze(points).segments.count { it.kind == SegmentKind.LIFT }
        val disturbed = twoClimbs(0.0, 5.0, -12.0)
        assertEquals(2, SegmentDetector.detect(disturbed).count { it.kind == SegmentKind.LIFT })
        assertEquals(1, lifts(disturbed))
        assertEquals(2, lifts(twoClimbs(0.0, 1.3, 0.0)))    // zu Fuß zum nächsten Lift
        assertEquals(2, lifts(twoClimbs(0.0, 10.0, -12.0))) // auf Ski hinüber
        assertEquals(2, lifts(twoClimbs(70.0, 5.0, -12.0))) // in eine andere Richtung
    }

    /** An der Station umsteigen und wieder anstehen bleibt getrennt. */
    @Test fun changingLiftsAtAStationStaysTwoRides() {
        val lift = resort.lifts.filter { it.kind == com.greg.skitracker.core.domain.LiftKind.CHAIR_LIFT }.maxBy { it.length }
        val points = rideUp(lift, emptyList(), 0).toMutableList()
        points += stand(points.last(), 200)
        val top = points.last()
        val next = GeoMath.destination(top.coordinate, 0.0, 1500.0)
        points += ride(listOf(top.coordinate, next), top.altitude, top.altitude + 400, 5.0, top.timestamp + 1)
        val kinds = LiftStops(resort.lifts).apply(SegmentDetector.detect(points), points, SegmentTuning.standard).map { it.kind }
        assertEquals(listOf(SegmentKind.LIFT, SegmentKind.QUEUE, SegmentKind.LIFT), kinds)
    }

    /** Restzeit im Lift aus dem eigenen Fortschritt: halbe Strecke, 5 m/s (wie iOS 4.20). */
    @Test fun liftProgressTellsTheTimeToTheTop() {
        val lift = resort.lifts.first { it.name == "Velillbahn" }
        val line = LiftLine.of(lift)!!
        val up = ride(lift.line, 2318.0, 2598.0, 5.0, t0) { 6 * sin(it / 40) }
        val progress = LiftProgress(resort.lifts)
        val half = up.take(up.size / 2)
        val status = progress.status(half)!!
        assertEquals(lift.groupKey, status.key)
        assertTrue(abs(status.fraction - 0.5) < 0.03, "${status.fraction}")
        assertTrue(abs(status.remaining - line.length / 2 / 5) < 15, "${status.remaining}")
        assertFalse(status.endsAtMiddleStation)
        assertEquals(null, progress.status(up.take(10)))   // gerade erst eingestiegen
        // Anstehen vorher macht die Fahrt nicht langsamer
        val queue = (0 until 60).map { TrackPoint(t0 - (60 - it), up[0].coordinate, 2318.0, 0.1, 8.0) }
        val early = progress.status(queue + up.take(40))!!
        assertTrue(abs(early.remaining - (line.length - 195) / 5) < 25, "${early.remaining}")
        assertEquals(null, progress.status(half + stand(half.last(), 120)))   // Lift steht
        assertEquals(null, progress.status(ride(lift.line.reversed(), 2598.0, 2318.0, 5.0, t0)))
    }

    /** Schon kurz nach dem Einsteigen, wenn die Erkennung die Fahrt noch für Gehen hält; wer wirklich geht, sitzt in keinem Lift (iOS 4.76). */
    @Test fun liftIsKnownSoonAfterBoarding() {
        val lift = resort.lifts.filter { it.kind == com.greg.skitracker.core.domain.LiftKind.CHAIR_LIFT }.maxBy { it.length }
        val progress = LiftProgress(resort.lifts)
        val riding = ride(lift.line, 2000.0, 2500.0, 5.0, t0).take(35)
        val segments = SegmentDetector.detect(riding)
        assertEquals(SegmentKind.WALK, segments.last().kind)
        assertEquals(lift.groupKey, progress.status(riding, segments)?.key)
        val walking = ride(lift.line, 2000.0, 2500.0, 1.2, t0).take(80)
        assertEquals(null, progress.status(walking, SegmentDetector.detect(walking)))
    }

    /** Ab der Mittelstation laufen A1 und A3 nebeneinander. Auch wenn der Ort näher an A3 liegt: Unten eingestiegen ist man in A1. */
    @Test fun parallelLiftIsDecidedByTheWholeRide() {
        val own = resort.lifts.filter { it.groupKey == "lift:A1" }.sortedBy { it.bottomElevation ?: 0.0 }
        val middle = own.last().line.first()
        val other = resort.lifts.filter { it.groupKey == "lift:A3" }.minBy { GeoMath.distance(it.line[0], middle) }
        val lower = ride(own.first().line, 1377.0, 1900.0, 6.0, t0)
        val points = lower + ride(other.line, 1900.0, 2300.0, 6.0, lower.last().timestamp + 1).take(150)
        val progress = LiftProgress(resort.lifts)
        assertEquals("lift:A3", progress.status(points.takeLast(120))?.key)
        assertEquals("lift:A1", progress.status(points.takeLast(120), ride = points)?.key)
    }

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

    /** [step]: Weg je Sekunde, null = passend zum Tempo. */
    private fun engine(speeds: List<Double>, accuracy: Double = 0.5, step: Double? = 15.0): TrackingEngine {
        val engine = TrackingEngine()
        var way = 0.0
        speeds.forEachIndexed { i, v ->
            if (i > 0) way += step ?: ((speeds[i - 1] + v) / 2)
            val p = GeoPoint(46.98 + way / 111_195.0, 10.31)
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
        assertTrue(engine(speeds, step = null).metrics.maxSpeed > 29.9)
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
