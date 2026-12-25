package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.safety.FallDetector
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Wie iOS Phase7Tests / AnalysisTests. */
class AnalysisTest {
    private val t0 = 1_768_638_600.0

    private fun slalom(turnLength: Double, amplitude: Double, length: Double, noise: Double = 0.0): List<TrackPoint> {
        val proj = LocalProjection(GeoPoint(46.97, 10.29))
        val rng = Random(1)
        var s = 0.0
        val out = mutableListOf<TrackPoint>()
        var i = 0
        while (s <= length) {
            val east = amplitude * sin(PI * s / turnLength) + if (noise > 0) rng.nextDouble(-noise, noise) else 0.0
            out.add(TrackPoint(t0 + i, proj.unproject(east, -s), 2500 - s * 0.3, 10.0, 5.0))
            s += 5; i += 1
        }
        return out
    }

    @Test
    fun countsTurnsOfASlalom() {
        val a = TurnAnalysis.analyze(slalom(20.0, 5.0, 600.0))!!
        assertTrue(abs(a.turns - 30) <= 3, "${a.turns}")
        assertTrue(abs((a.averageTurnLength ?: 0.0) - 20) < 3)
        assertTrue((a.rhythm ?: 0.0) > 80)
        assertEquals(TurnAnalysis.Style.MEDIUM_TURNS, a.style)
    }

    @Test
    fun longCarvingTurns() {
        val a = TurnAnalysis.analyze(slalom(45.0, 10.0, 900.0))!!
        assertTrue(abs(a.turns - 20) <= 3)
        assertEquals(TurnAnalysis.Style.LONG_TURNS, a.style)
    }

    @Test
    fun straightLineHasNoTurns() {
        val a = TurnAnalysis.analyze(slalom(20.0, 0.0, 500.0, 1.0))!!
        assertTrue(a.turns <= 2)
        assertEquals(TurnAnalysis.Style.STRAIGHT, a.style)
    }

    @Test
    fun tooShortRunIsSkipped() = assertNull(TurnAnalysis.analyze(slalom(20.0, 5.0, 80.0)))

    private val slope = GeoPoint(46.96, 10.30)
    private fun reading(t: Double, speed: Double, at: GeoPoint = slope) =
        LocationReading(t0 + t, at, 2000.0, 5.0, speed = speed)

    private fun run(rs: List<LocationReading>, d: FallDetector = FallDetector()) = rs.mapNotNull { d.process(it) }

    @Test
    fun abruptStopThenLyingStillAlerts() {
        val r = (0 until 10).map { reading(it.toDouble(), 14.0) } + reading(10.0, 6.0) +
            (11 until 80).map { reading(it.toDouble(), 0.2) }
        val alerts = run(r)
        assertEquals(1, alerts.size)
        assertEquals(14.0, alerts.first().speedBefore)
    }

    @Test
    fun stopAndSkiOnDoesNotAlert() {
        val away = GeoPoint(46.9595, 10.30)
        val r = (0 until 10).map { reading(it.toDouble(), 14.0) } + (10 until 30).map { reading(it.toDouble(), 0.3) } +
            (30 until 90).map { reading(it.toDouble(), 6.0, away) }
        assertTrue(run(r).isEmpty())
    }

    @Test
    fun noAlertAtLiftBase() {
        val r = (0 until 10).map { reading(it.toDouble(), 14.0) } + (10 until 90).map { reading(it.toDouble(), 0.0) }
        assertTrue(run(r, FallDetector(liftBases = listOf(GeoPoint(46.9603, 10.3001)))).isEmpty())
    }

    @Test
    fun replaysRaiseNoFalseAlarms() {
        for (file in Fixtures.replays) {
            val d = FallDetector(Fixtures.ischgl)
            val alerts = Fixtures.replay(file).entries.count {
                when (val e = it.event) {
                    is SensorEvent.Location -> d.process(e.reading) != null
                    is SensorEvent.Altitude -> d.process(e.reading) != null
                    else -> false
                }
            }
            assertEquals(0, alerts, file)
        }
    }

    private fun segment(kind: SegmentKind, start: Double, dur: Double, key: String? = null) = Segment(
        kind, t0 + start, t0 + start + dur, 0, 0,
        matches = key?.let { listOf(com.greg.skitracker.core.matching.ElementMatch(it, null, 0, 0, 100.0)) },
    )

    @Test
    fun waitTimesPerLiftAndHour() {
        val day = DayInput(
            "d1", t0,
            listOf(
                segment(SegmentKind.QUEUE, 0.0, 300.0), segment(SegmentKind.LIFT, 300.0, 400.0, "lift:A1"),
                segment(SegmentKind.RUN, 700.0, 300.0),
                segment(SegmentKind.LIFT, 1000.0, 400.0, "lift:A1"),
                segment(SegmentKind.QUEUE, 1400.0, 60.0), segment(SegmentKind.LIFT, 1460.0, 300.0, "lift:B2"),
            ),
            null,
        )
        val w = WaitTimes(listOf(day))
        assertEquals(3, w.liftRides)
        assertEquals(360.0, w.total)
        val a1 = w.stats("lift:A1")!!
        assertEquals(2, a1.count)
        assertEquals(150.0, a1.average)
        assertEquals(300.0, a1.longest)
        assertEquals("lift:A1", w.lifts.first().key)
        assertEquals(60.0, w.stats("lift:B2")!!.median)
    }

    @Test
    fun recordsAndCollectionFromRealDay() {
        val (engine, points) = Fixtures.track("ischgl_real_day.skireplay")
        val result = DayAnalyzer(resortFor = { Fixtures.ischgl }).analyze(points)
        val day = DayInput("real", points.first().timestamp, result.segments, engine.metrics.maxAltitude)
        val records = RecordBook(listOf(day))
        assertEquals(DaySummary(result.segments).runs.size, records.runCount)
        assertNotNull(records.entry(RecordBook.Entry.Kind.TOP_SPEED))
        assertEquals(2, records.pistes["piste:11"]?.count)
        val collection = PisteCollection(Fixtures.ischgl, records)
        assertTrue(collection.items.isNotEmpty())
        assertTrue(collection.drivenCount > 0)
        assertTrue(collection.badges.first { it.id == "first" }.achieved)
        // Laufender Skitag: Neues von heute gilt sofort als gefahren, schon Gefahrenes zählt weiter (iOS 4.39)
        val fresh = collection.items.first { !it.driven }; val known = collection.items.first { it.driven }
        val now = collection.adding(mapOf(fresh.key to 1, known.key to 2, "piste:gibt es nicht" to 1))
        assertEquals(collection.drivenCount + 1, now.drivenCount)
        assertEquals(known.count + 2, now.items.first { it.key == known.key }.count)
        // natürliche Sortierung: 2 vor 10
        assertTrue(PisteCollection.naturalCompare("2", "10") < 0)
        val stats = ElementStats("piste:11", listOf(day))
        assertEquals(2, stats.count)
    }

    @Test
    fun speedScaleEnds() {
        assertEquals("#3b5bdb", SpeedScale.hex(0.0))
        assertEquals("#e03131", SpeedScale.hex(100.0))
    }

    @Test
    fun techniqueDemoHasJumps() {
        val (_, points) = Fixtures.track("ischgl_technique_demo.skireplay")
        val segments = com.greg.skitracker.core.tracking.SegmentDetector.detect(points)
        val runs = segments.filter { it.kind == SegmentKind.RUN }
        val techniques = runs.mapNotNull { MotionTechnique.analyze(points.subList(it.startIndex, it.endIndex + 1), it.startIndex) }
        assertTrue(techniques.isNotEmpty())
        assertTrue(techniques.sumOf { it.jumps.size } > 0)
        assertTrue(techniques.maxOf { it.maxLean } > 10)
        val live = LiveTechnique.of(points)
        assertTrue(live.hasData)
        assertTrue(live.jumps > 0)
    }

    @Test
    fun timelineFindsPointsAndSegments() {
        val (_, points) = Fixtures.track("ischgl_synthetic_day.skireplay")
        val segments = com.greg.skitracker.core.tracking.SegmentDetector.detect(points)
        val i = DayTimeline.index(points[100].timestamp + 0.1, points)
        assertEquals(100, i)
        assertTrue(DayTimeline.segment(i, segments)!!.let { i in it.startIndex..it.endIndex })
    }
}
