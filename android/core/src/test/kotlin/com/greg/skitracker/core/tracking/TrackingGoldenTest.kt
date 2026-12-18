package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.power.PowerProfile
import com.greg.skitracker.core.power.PowerSettings
import com.greg.skitracker.core.sensors.SensorEvent
import kotlinx.serialization.json.Json
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Gleiche Golden-Tests wie iOS (TrackingEngineGoldenTests, SegmentGoldenTests, PowerPolicyTests). */
class TrackingGoldenTest {
    private fun rel(v: Double, e: Double) = abs(v - e) / e

    @Test
    fun engineHitsSyntheticDayTargets() {
        val log = Fixtures.replay("ischgl_synthetic_day.skireplay")
        val expected = log.header.expected!!
        val (engine, _) = Fixtures.track("ischgl_synthetic_day.skireplay")
        val m = engine.metrics
        println("distance ${m.distance} / ${expected.distance}, descent ${m.descent} / ${expected.descent}, max ${m.maxSpeed} / ${expected.maxSpeed}, moving ${m.movingTime} / ${expected.movingTime}")
        assertTrue(rel(m.distance, expected.distance) < 0.05)
        assertTrue(rel(m.descent, expected.descent) < 0.03)
        assertTrue(rel(m.ascent, expected.ascent) < 0.03)
        assertTrue(rel(m.maxSpeed, expected.maxSpeed) < 0.05)
        assertTrue(rel(m.movingTime, expected.movingTime) < 0.08)
        assertTrue(m.rejectedCount >= 1)
        assertTrue(m.minAltitude!! in 1370.0..1430.0)
        assertTrue(m.maxAltitude!! in 2690.0..2750.0)
        assertTrue(m.averageMovingSpeed > 3)
    }

    @Test
    fun segmentCountsMatchEveryReplay() {
        for (file in listOf("ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay")) {
            val log = Fixtures.replay(file)
            val expected = log.header.expected!!
            val (_, points) = Fixtures.track(file)
            val segments = SegmentDetector.detect(points)
            val summary = DaySummary(segments)
            assertEquals(expected.runs, summary.runs.size, "$file runs")
            assertEquals(expected.lifts, summary.lifts.size, "$file lifts")
            // lückenlos, ohne Überlappung, Nachbarn verschieden
            assertEquals(0, segments.first().startIndex)
            assertEquals(points.size - 1, segments.last().endIndex)
            assertTrue(segments.zipWithNext().all { (a, b) -> a.endIndex + 1 == b.startIndex && a.kind != b.kind })
            // Grenzen passen zu den Soll-Abschnitten
            for (kind in listOf(SegmentKind.RUN, SegmentKind.LIFT)) {
                val truth = log.truth.indices.filter { log.truth[it].kind == kind }.map { i ->
                    val end = if (i + 1 < log.truth.size) log.truth[i + 1].offset else log.duration
                    (log.header.startDate + log.truth[i].offset) to (log.header.startDate + end)
                }
                val found = segments.filter { it.kind == kind }
                if (truth.size != found.size) continue
                for ((t, s) in truth.zip(found)) {
                    assertTrue(abs(s.start - t.first) < 30, "$file $kind Start")
                    assertTrue(abs(s.end - t.second) < 30, "$file $kind Ende")
                }
            }
            val descent = summary.runs.sumOf { it.descent }
            assertTrue(descent > expected.descent * 0.9)
            assertTrue(abs(summary.runs.maxOf { it.maxSpeed } - expected.maxSpeed) / expected.maxSpeed < 0.15)
            assertTrue(summary.lifts.all { it.ascent > 100 })
            assertTrue(segments.filter { it.kind == SegmentKind.QUEUE }.all { it.duration < 20 * 60 })
            assertTrue(segments.any { it.kind == SegmentKind.PAUSE && it.duration > 25 * 60 })
        }
    }

    @Test
    fun detectionSurvivesThrottledGPS() {
        for (file in Fixtures.replays) {
            val log = Fixtures.replay(file)
            val expected = log.header.expected ?: continue
            val policy = PowerPolicy(PowerSettings(profile = PowerProfile.BATTERY_SAVER))
            val engine = TrackingEngine()
            var lastDelivered: GeoPoint? = null
            var kept = 0
            var total = 0
            for (entry in log.entries) {
                policy.process(entry.event)
                val ev = entry.event
                if (ev is SensorEvent.Location) {
                    total += 1
                    val filter = policy.configuration.distanceFilter
                    val last = lastDelivered
                    if (last != null && GeoMath.distance(last, ev.reading.coordinate) < filter) continue
                    lastDelivered = ev.reading.coordinate
                    kept += 1
                }
                engine.process(ev)
            }
            val summary = DaySummary(SegmentDetector.detect(engine.drainPoints()))
            println("$file kept $kept of $total")
            assertTrue(kept < total)
            assertEquals(expected.runs, summary.runs.size, "$file runs")
            assertEquals(expected.lifts, summary.lifts.size, "$file lifts")
        }
    }

    @Test
    fun engineStateSurvivesSerialization() {
        val log = Fixtures.replay("ischgl_hard_day.skireplay")
        val half = log.entries.size / 2
        val a = TrackingEngine()
        log.entries.take(half).forEach { a.process(it.event) }
        val json = Json.encodeToString(TrackingEngine.serializer(), a)
        val b = Json { ignoreUnknownKeys = true }.decodeFromString(TrackingEngine.serializer(), json)
        val pointsA = a.drainPoints()
        val pointsB = b.drainPoints()
        assertEquals(pointsA, pointsB)
        log.entries.drop(half).forEach { a.process(it.event); b.process(it.event) }
        assertEquals(a.metrics, b.metrics)
    }

    @Test
    fun walkingModeHasLowerThresholds() {
        assertEquals(0.3, TrackingMode.WALKING_TEST.trackingTuning.stationarySpeed)
        assertEquals(4.0, TrackingMode.WALKING_TEST.segmentTuning.minLiftAscent)
        assertEquals(1.0, TrackingMode.SKI.trackingTuning.stationarySpeed)
    }
}
