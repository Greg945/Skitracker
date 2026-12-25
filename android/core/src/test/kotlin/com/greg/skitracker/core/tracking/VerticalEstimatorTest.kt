package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import kotlinx.serialization.json.Json
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.assertFalse

/** Höhe mit Barometer-Prüfung (Gegenstück zu `VerticalEstimatorTests.swift`, gleiche synthetische Fälle). */
class VerticalEstimatorTest {
    /** Fester Zufall (LCG + Box-Muller) wie auf iOS. */
    class Noise(var state: ULong) {
        fun uniform(): Double {
            state = state * 6364136223846793005UL + 1442695040888963407UL
            return (state shr 11).toDouble() / (1L shl 53).toDouble()
        }

        fun gauss(): Double {
            val u = maxOf(uniform(), 1e-12)
            val v = uniform()
            return sqrt(-2 * ln(u)) * cos(2 * PI * v)
        }
    }

    private val t0 = 1_800_000_000.0

    /** Lift 600 s (+300 m), Abfahrt 400 s (−300 m), wiederholt. */
    private fun skiProfile(t: Double): Double {
        val c = t % 1000
        return if (c < 600) 2000 + 300 * c / 600 else 2300 - 300 * (c - 600) / 400
    }

    private data class Day(val events: List<SensorEvent>, val ascent: Double, val descent: Double)

    private fun day(blocked: Boolean, drift: Double = 0.0, duration: Int = 4000, seed: ULong = 1UL, stuck: ClosedFloatingPointRange<Double>? = null): Day {
        val noise = Noise(seed)
        val events = mutableListOf<SensorEvent>()
        var ascent = 0.0
        var descent = 0.0
        var stuckAt: Double? = null
        for (i in 0..duration) {
            val t = i.toDouble()
            val h = skiProfile(t)
            if (i > 0) { val dh = h - skiProfile(t - 1); if (dh > 0) ascent += dh else descent -= dh }
            val rel = when {
                blocked -> 0.3 * noise.gauss()
                stuck != null && t in stuck -> { if (stuckAt == null) stuckAt = h - skiProfile(0.0); stuckAt!! + 0.15 * noise.gauss() }
                stuck != null && t > stuck.endInclusive -> stuckAt!! + h - skiProfile(stuck.endInclusive) + 0.15 * noise.gauss()
                else -> h - skiProfile(0.0) + drift * t / 3600 + 0.15 * noise.gauss()
            }
            events += SensorEvent.Altitude(AltitudeReading(t0 + t, rel))
            events += SensorEvent.Location(
                LocationReading(
                    t0 + t + 0.5, GeoPoint(47 + t * 3e-5, 10.3), altitude = h + 4 * noise.gauss(),
                    horizontalAccuracy = 5.0, verticalAccuracy = 5.0, speed = 5.0, speedAccuracy = 0.5,
                ),
            )
        }
        return Day(events, ascent, descent)
    }

    private fun run(events: List<SensorEvent>, suspect: Boolean = false, usesBarometer: Boolean = true): Triple<TrackingEngine, List<Double>, List<TrackPoint>> {
        val engine = TrackingEngine(TrackingTuning().let { it.copy(vertical = it.vertical.copy(barometerSuspect = suspect, usesBarometer = usesBarometer)) })
        val switches = mutableListOf<Double>()
        var mode: AltitudeSource? = null
        val start = events.first().timestamp
        for (e in events) {
            engine.process(e)
            val now = engine.metrics.altitudeSource
            if (now != null && mode != null && now != mode && e.timestamp - start > 5) switches += e.timestamp - start
            mode = now
        }
        return Triple(engine, switches, engine.drainPoints())
    }

    private fun rel(a: Double, b: Double) = abs(a - b) / b

    // Schalter „Barometer benutzen“ (wie iOS 4.4)

    /** Ausgeschaltet zählt nur das GPS, auch wenn das Barometer gut misst: dieselben Höhenmeter wie ganz ohne Barometer. */
    @Test
    fun switchedOffBarometerIsNeverUsed() {
        val d = day(blocked = false, drift = 2.0)
        val (off, switches, points) = run(d.events, usesBarometer = false)
        assertTrue(switches.isEmpty(), "Wechsel $switches")
        assertTrue(points.all { it.altitudeSource == AltitudeSource.GPS })
        assertFalse(off.verticalEstimator.hasBarometer)
        assertNull(off.verticalEstimator.barometerWorks(VerticalTuning.standard))
        assertTrue(rel(off.metrics.ascent, d.ascent) < 0.1, "Hm ${off.metrics.ascent} statt ${d.ascent}")
        val (gpsOnly, _, _) = run(d.events.filter { it is SensorEvent.Location })
        assertTrue(abs(off.metrics.ascent - gpsOnly.metrics.ascent) < 5)
    }

    /** Umschalten mitten im Skitag: Die Höhe springt nicht, danach gilt sofort die neue Quelle. */
    @Test
    fun switchingDuringTheDayDoesNotJump() {
        val d = day(blocked = false, drift = 2.0)
        val engine = TrackingEngine()
        var before: Double? = null
        val sources = HashMap<Int, AltitudeSource?>()
        for (e in d.events) {
            val t = (e.timestamp - t0).toInt()
            engine.tuning = engine.tuning.copy(vertical = engine.tuning.vertical.copy(usesBarometer = t !in 1200 until 2400))
            engine.process(e)
            val now = engine.metrics.currentAltitude ?: 0.0
            val b = before
            if (b != null && b > 0 && (t == 1200 || t == 2400)) assertTrue(abs(now - b) < 6, "Sprung bei $t: $b -> $now")
            before = now
            sources[t] = engine.metrics.altitudeSource
        }
        assertEquals(AltitudeSource.BAROMETER, sources[1100])
        assertEquals(AltitudeSource.GPS, sources[1200])
        assertEquals(AltitudeSource.GPS, sources[2399])
        assertEquals(AltitudeSource.BAROMETER, sources[2401])
        assertEquals(AltitudeSource.BAROMETER, sources[4000])
        assertTrue(rel(engine.metrics.ascent, d.ascent) < 0.1)
    }

    /** Tagesreplays ohne Barometer: Abfahrten und Lifte stimmen, Höhenmeter ± 20 %. */
    @Test
    fun replaysWithSwitchedOffBarometer() {
        for (file in listOf("ischgl_synthetic_day.skireplay", "ischgl_real_day.skireplay")) {
            val log = Fixtures.replay(file)
            val expected = log.header.expected ?: continue
            val (_, _, points) = run(log.entries.map { it.event }, usesBarometer = false)
            val result = DayAnalyzer().analyze(points)
            val summary = DaySummary(result.segments)
            assertEquals(expected.runs, summary.runs.size, file)
            assertEquals(expected.lifts, summary.lifts.size, file)
            val corrected = result.correctedElevation
            val descent = corrected?.second ?: summary.runs.sumOf { it.descent }
            assertTrue(rel(descent, expected.descent) < 0.2, "$file descent $descent vs ${expected.descent}")
        }
    }

    /** Nach einem Ausfall beginnt die nächste Aufnahme mit GPS-Höhe: kein Wechsel mehr, Höhenmeter von Anfang an. */
    @Test
    fun suspectBarometerStartsWithGPS() {
        val d = day(blocked = true)
        val (first, _, _) = run(d.events)
        assertEquals(false, first.verticalEstimator.barometerWorks(VerticalTuning.standard))
        val (next, switches, points) = run(d.events, suspect = true)
        assertTrue(switches.isEmpty(), "Wechsel $switches")
        assertTrue(points.all { it.altitudeSource == AltitudeSource.GPS })
        assertEquals(false, next.verticalEstimator.barometerWorks(VerticalTuning.standard))
        val a = next.metrics.ascent
        val b = first.metrics.ascent
        println("verdächtig: Hm $a statt $b, Wahrheit ${d.ascent}")
        assertTrue(rel(a, d.ascent) < 0.1)
        assertTrue(rel(a, d.ascent) < rel(b, d.ascent))
    }

    /** Misst das Barometer wieder, kommt es im ersten Lift zurück und gilt danach als gesund. */
    @Test
    fun recoveredBarometerIsUsedAgain() {
        val d = day(blocked = false, drift = 2.0)
        val (engine, switches, _) = run(d.events, suspect = true)
        assertEquals(1, switches.size, "Wechsel $switches")
        assertTrue(switches.first() <= 180, "zurück bei ${switches.first()} s")
        assertEquals(AltitudeSource.BAROMETER, engine.metrics.altitudeSource)
        assertEquals(true, engine.verticalEstimator.barometerWorks(VerticalTuning.standard))
        assertTrue(rel(engine.metrics.ascent, d.ascent) < 0.05, "Hm ${engine.metrics.ascent} statt ${d.ascent}")
    }

    /** Ohne Höhenänderung kein Urteil: das gemerkte bleibt stehen. */
    @Test
    fun noVerdictWithoutElevation() {
        val e = VerticalEstimator()
        for (i in 0 until 600) {
            val t = t0 + i
            e.addBarometer(0.0, t, VerticalTuning.standard)
            e.addGPS(500.0, 4.0, 1.5, t, VerticalTuning.standard)
        }
        assertEquals(null, e.barometerWorks(VerticalTuning.standard))
    }

    /** Barometer hängt 600–1200 s: auf GPS und zurück, beide Wechsel ohne Sprung (wie iOS, Build 22). */
    @Test
    fun stuckBarometerSwitchesToGPSAndBackWithoutJump() {
        for (seed in listOf(1UL, 2UL, 3UL)) {
            val d = day(blocked = false, seed = seed, stuck = 600.0..1200.0)
            val engine = TrackingEngine()
            data class Switch(val t: Double, val mode: AltitudeSource, val jump: Double)
            val switches = mutableListOf<Switch>()
            var mode: AltitudeSource? = null
            val start = d.events.first().timestamp
            for (e in d.events) {
                val before = engine.metrics.currentAltitude
                engine.process(e)
                val now = engine.metrics.altitudeSource
                val after = engine.metrics.currentAltitude
                if (now != null && mode != null && now != mode && before != null && after != null && e.timestamp - start > 5) {
                    switches += Switch(e.timestamp - start, now, after - before)
                }
                mode = now
            }
            val toGPS = switches.firstOrNull { it.mode == AltitudeSource.GPS }
            val back = switches.firstOrNull { it.mode == AltitudeSource.BAROMETER && it.t > (toGPS?.t ?: 0.0) }
            assertTrue(toGPS != null && toGPS.t > 600 && toGPS.t < 720, "seed $seed: Wechsel auf GPS bei ${toGPS?.t}")
            assertTrue(back != null && back.t > 1200 && back.t < 1500, "seed $seed: zurück bei ${back?.t}")
            for (s in switches) assertTrue(abs(s.jump) < 1, "seed $seed: Sprung ${s.jump} m bei ${s.t} s")
            assertEquals(AltitudeSource.BAROMETER, engine.metrics.altitudeSource, "seed $seed")
            assertTrue(rel(engine.metrics.ascent, d.ascent) < 0.1, "seed $seed: ascent ${engine.metrics.ascent} vs ${d.ascent}")
        }
    }

    @Test
    fun blockedBarometerSwitchesToGPSAndCountsElevation() {
        val d = day(blocked = true)
        val (engine, switches, points) = run(d.events)
        assertTrue(switches.isNotEmpty() && switches.first() <= 136, "Wechsel bei $switches")
        assertEquals(AltitudeSource.GPS, engine.metrics.altitudeSource)
        assertTrue((engine.metrics.barometerSlope ?: 1.0) < 0.2)
        assertTrue(rel(engine.metrics.ascent, d.ascent) < 0.2)
        assertTrue(rel(engine.metrics.descent, d.descent) < 0.2)
        val summary = DaySummary(SegmentDetector.detect(points))
        assertEquals(4, summary.lifts.size)
        assertEquals(4, summary.runs.size)
    }

    @Test
    fun healthyBarometerWithWeatherDriftStaysInBarometerMode() {
        val d = day(blocked = false, drift = 6.0)
        val (engine, switches, points) = run(d.events)
        assertTrue(switches.isEmpty(), "Wechsel bei $switches")
        assertEquals(AltitudeSource.BAROMETER, engine.metrics.altitudeSource)
        assertTrue(abs((engine.metrics.barometerSlope ?: 0.0) - 1) < 0.15)
        assertTrue(rel(engine.metrics.ascent, d.ascent) < 0.05)
        assertTrue(rel(engine.metrics.descent, d.descent) < 0.05)
        assertTrue(DayAnalyzer().analyze(points).altitudeSpans.isEmpty())
    }

    @Test
    fun bundledReplaysKeepTheBarometer() {
        for (file in Fixtures.replays) {
            val (_, switches, points) = run(Fixtures.replay(file).entries.map { it.event })
            assertTrue(switches.isEmpty(), "$file: Wechsel bei $switches")
            val result = DayAnalyzer().analyze(points)
            assertNull(result.correctedElevation, file)
            assertTrue(result.altitudeSpans.isEmpty(), file)
        }
    }

    @Test
    fun replayWithBlockedBarometer() {
        for (file in listOf("ischgl_synthetic_day.skireplay", "ischgl_real_day.skireplay")) {
            val log = Fixtures.replay(file)
            val expected = log.header.expected ?: continue
            val noise = Noise(7UL)
            val events = log.entries.map { e ->
                val ev = e.event
                if (ev is SensorEvent.Altitude) SensorEvent.Altitude(ev.reading.copy(relativeAltitude = 0.3 * noise.gauss())) else ev
            }
            val (engine, _, points) = run(events)
            val result = DayAnalyzer().analyze(points)
            val summary = DaySummary(result.segments)
            assertEquals(AltitudeSource.GPS, engine.metrics.altitudeSource, file)
            assertEquals(expected.runs, summary.runs.size, file)
            assertEquals(expected.lifts, summary.lifts.size, file)
            // Live ohne die wandernde GPS-Höhe in Pausen (vorher bis +21 %)
            assertTrue(rel(engine.metrics.ascent, expected.ascent) < 0.1, "$file ascent ${engine.metrics.ascent} vs ${expected.ascent}")
            assertTrue(rel(engine.metrics.descent, expected.descent) < 0.1, "$file descent ${engine.metrics.descent} vs ${expected.descent}")
            val corrected = assertNotNull(result.correctedElevation, file)
            assertTrue(rel(corrected.second, expected.descent) < 0.2, file)
            assertTrue(rel(corrected.first, expected.ascent) < 0.2, file)
            assertEquals(1, result.altitudeSpans.size, file)
        }
    }

    @Test
    fun gpsFilterRejectsOutliers() {
        val v = VerticalEstimator()
        for (s in 0 until 60) v.addGPS(1500 + if (s == 30) 80.0 else 0.0, 4.0, 3.0, t0 + s, VerticalTuning.standard)
        assertTrue(abs((v.gpsHeight ?: 0.0) - 1500) < 0.5)
        assertEquals(AltitudeSource.GPS, v.mode)
    }

    @Test
    fun gpsWithPoorVerticalAccuracyIsNotUsed() {
        val v = VerticalEstimator()
        v.addGPS(1500.0, 4.0, 3.0, t0, VerticalTuning.standard)
        v.addGPS(1600.0, 20.0, 3.0, t0 + 1, VerticalTuning.standard)
        assertEquals(1500.0, v.gpsHeight)
    }

    @Test
    fun checkNeedsEnoughSwingAndSignal() {
        val tuning = VerticalTuning.standard
        val times = (0 until 100).map { it.toDouble() }
        val flat = times.map { 1500.0 }
        assertNull(BaroCheck.evaluate(times, times.map { 1500 + it * 0.05 }, flat, tuning))
        val climb = times.map { 1500 + it * 0.2 }
        assertTrue(BaroCheck.evaluate(times, climb, flat, tuning)!!.isImplausible(tuning))
        val healthy = BaroCheck.evaluate(times, climb, times.map { it * 0.2 }, tuning)!!
        assertTrue(healthy.isPlausible(tuning))
        assertEquals(1.0, healthy.slope, 1e-9)
        assertNull(BaroCheck.evaluate(times, climb, flat, tuning, referenceNoise = 10.0))
    }

    @Test
    fun standstillDoesNotCountAsBlockedBarometer() {
        val v = VerticalEstimator()
        val noise = Noise(3UL)
        for (s in 0 until 1200) {
            val t = t0 + s
            v.addBarometer(0.1 * noise.gauss(), t, VerticalTuning.standard)
            v.addGPS(1500 + 8 * sin(s / 120.0) + 2 * noise.gauss(), 4.0, 0.1, t + 0.5, VerticalTuning.standard)
        }
        assertEquals(AltitudeSource.BAROMETER, v.mode)
    }

    @Test
    fun engineStateRoundTripsThroughJSON() {
        val (engine, _, _) = run(day(blocked = true, duration = 800).events)
        val json = Json { ignoreUnknownKeys = true }
        val back = json.decodeFromString(TrackingEngine.serializer(), json.encodeToString(TrackingEngine.serializer(), engine))
        assertEquals(engine.metrics.ascent, back.metrics.ascent)
        assertEquals(engine.verticalEstimator.altitude, back.verticalEstimator.altitude)
        assertEquals(engine.verticalEstimator.mode, back.verticalEstimator.mode)
    }

    @Test
    fun reanalysisIsIdempotentAndOldPointsStayUnchanged() {
        val (_, _, points) = run(day(blocked = true).events)
        val result = VerticalReanalysis.analyze(points)
        assertTrue(result.corrected)
        assertTrue(result.points.all { it.altitudeSource == AltitudeSource.GPS })
        val again = VerticalReanalysis.analyze(result.points)
        assertTrue(!again.corrected)
        val old = points.map { it.copy(altitudeSource = null, gpsAltitude = null, gpsVerticalAccuracy = null) }
        assertEquals(old, VerticalReanalysis.analyze(old).points)
    }

    /** Gelände unter [skiProfile]: Die Länge steht für die Zeit. Im Lift hängt man 40 m darüber (wie iOS 4.18). */
    private fun profileTerrain(error: Double = 0.0) = com.greg.skitracker.core.geo.ElevationModel { _, lon ->
        val t = kotlin.math.round((lon - 10) * 1e5)
        val onLift = t % 1000 < 600
        skiProfile(t) - 1 - (if (onLift) 40 else 0) + error
    }

    /** GPS-Höhe mit festem Fehler und Rauschen, ohne Barometer. */
    private fun gpsDay(bias: Double): List<TrackPoint> {
        val noise = Noise(5UL)
        return (0..4000).map { i ->
            val t = i.toDouble()
            val h = skiProfile(t) + bias + 3 * noise.gauss()
            TrackPoint(t0 + t, com.greg.skitracker.core.domain.GeoPoint(47.0, 10 + t * 1e-5), h, 8.0, 5.0,
                altitudeSource = AltitudeSource.GPS, gpsAltitude = h, gpsVerticalAccuracy = 6.0)
        }
    }

    @Test fun terrainRemovesTheGPSAltitudeError() {
        fun error(r: VerticalReanalysis.Result): Double {
            val e = r.points.map { it.altitude - skiProfile(it.timestamp - t0) }
            return sqrt(e.sumOf { it * it } / e.size)
        }
        val day = gpsDay(12.0)
        assertTrue(error(VerticalReanalysis.analyze(day)) > 11)
        val result = VerticalReanalysis.analyze(day, terrain = profileTerrain())
        assertTrue(error(result) < 3, "${error(result)}")
        assertFalse(VerticalReanalysis.analyze(result.points, terrain = profileTerrain()).corrected)
    }

    @Test fun terrainThatDoesNotFitIsIgnored() {
        val day = gpsDay(0.0)
        kotlin.test.assertEquals(VerticalReanalysis.analyze(day).points, VerticalReanalysis.analyze(day, terrain = profileTerrain(60.0)).points)
    }

    /** Unbrauchbare GPS-Höhe (gemeldet 52 m, wandert um ±60 m): Dann zählt fast nur das Gelände unter dem Ort (iOS 4.67). */
    @Test fun terrainReplacesAnUnusableGPSAltitude() {
        val day = gpsDay(0.0).mapIndexed { i, p ->
            val h = p.altitude + 60 * sin(i / 50.0)
            p.copy(altitude = h, gpsAltitude = h, gpsVerticalAccuracy = 52.0, horizontalAccuracy = 40.0)
        }
        val ground = com.greg.skitracker.core.geo.ElevationModel { _, lon -> skiProfile(kotlin.math.round((lon - 10) * 1e5)) - 1 }
        val result = VerticalReanalysis.analyze(day, terrain = ground)
        val mean = result.points.map { abs(it.altitude - skiProfile(it.timestamp - t0)) }.average()
        assertTrue(mean < 8, "$mean")
    }

    /** Eine Stunde Hütte mit wandernder GPS-Höhe bringt keine Höhenmeter, und je ungenauer das GPS, desto höher die Schwelle (iOS 4.72). */
    @Test fun wanderingAltitudeInTheHutDoesNotCount() {
        fun point(t: Double, h: Double, speed: Double) = TrackPoint(t0 + t, GeoPoint(47.0, 10.3), h, speed, 20.0,
            altitudeSource = AltitudeSource.GPS, gpsAltitude = h, gpsVerticalAccuracy = 20.0)
        val down = (0..100).map { point(it.toDouble(), 2700.0 - 3 * it, 12.0) }
        val hut = (1..720).map { point(100 + 5.0 * it, 2400 + 15 * sin(it / 20.0), 0.2) }
        val again = (1..100).map { point(3700.0 + it, 2400.0 - 3 * it, 12.0) }
        val descent = DayAnalyzer.elevation(down + hut + again, SegmentTuning.standard).second
        assertTrue(abs(descent - 600) < 15, "$descent")
        assertEquals(4.0, VerticalTuning.standard.gpsHysteresis(5.0))
        assertEquals(4.0, VerticalTuning.standard.gpsHysteresis(null))
        assertEquals(18.0, VerticalTuning.standard.gpsHysteresis(30.0), 1e-9)
    }

    /** Die Höhenmeter eines Tages mit GPS-Höhe kommen aus der geglätteten Höhe, nicht aus dem Zählwerk der Aufnahme. */
    @Test fun finishedGPSDayUsesTheSmoothedClimb() {
        val store = com.greg.skitracker.core.store.DayStore(java.nio.file.Files.createTempDirectory("gpsday").toFile())
        val day = store.startDay(t0)
        val done = store.finish(day, TrackingEngine(), gpsDay(0.0), now = t0 + 4000)
        assertTrue(kotlin.math.abs(done.descent - 1200) / 1200 < 0.05, "${done.descent}")
        assertTrue(kotlin.math.abs(done.ascent - 1200) / 1200 < 0.05, "${done.ascent}")
    }
}
