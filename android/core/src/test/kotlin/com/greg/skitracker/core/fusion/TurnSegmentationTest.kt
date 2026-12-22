package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.analysis.Turn
import com.greg.skitracker.core.analysis.TurnSegmentation
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.LocalFrame
import com.greg.skitracker.core.geo.TerrainTiles
import com.greg.skitracker.core.sensors.Quaternion
import java.io.File
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Schwunganalyse aus der fusionierten Bahn gegen die Soll-Schwünge der Demo (wie `TurnSegmentationTests.swift`). */
class TurnSegmentationTest {
    private val loaded by lazy {
        val demo = FusionTest.loadDemo()
        val input = demo.input()!!
        val run = FusionEngine.fuse(input)!!
        Triple(TurnSegmentation.analyze(run), input.startDate - demo.start, run)
    }

    private data class Truth(val start: Double, val end: Double, val left: Boolean, val lean: Double, val radius: Double)

    private val truth by lazy {
        FusionTest.loadDemo().let { demo ->
            File(System.getProperty("replayDir") ?: "../../ios/Skitracker/Resources/Replays", "ischgl_fusion_demo.skireplay")
                .readLines().filter { it.contains("\"truthTurn\"") }.map { line ->
                    val o = kotlinx.serialization.json.Json.parseToJsonElement(line) as kotlinx.serialization.json.JsonObject
                    fun d(k: String) = (o[k] as kotlinx.serialization.json.JsonPrimitive).content.toDouble()
                    Truth(d("t"), d("end"), (o["dir"] as kotlinx.serialization.json.JsonPrimitive).content == "left", d("lean"), d("radius"))
                }
        }
    }

    @Test
    fun turnsMatchTheTruth() {
        val (report, offset, _) = loaded
        assertEquals(52, truth.size)
        val inside = report.turns.filter { it.mid + offset > truth.first().start && it.mid + offset < truth.last().end }
        assertEquals(truth.size, inside.size, "${inside.size} statt ${truth.size} Schwünge")
        var wd = 0.0
        var wr = 0.0
        var wl = 0.0
        var biasRadius = 0.0
        var biasLean = 0.0
        for (t in truth) {
            val mid = (t.start + t.end) / 2
            val found = report.turns.minBy { abs(it.mid + offset - mid) }
            assertEquals(t.left, found.direction == Turn.Direction.LEFT)
            wd = max(wd, abs(found.duration - (t.end - t.start)))
            wr = max(wr, abs(found.radius - t.radius) / t.radius)
            wl = max(wl, abs(found.peakLean - t.lean))
            biasRadius += (found.radius - t.radius) / t.radius / truth.size
            biasLean += (found.peakLean - t.lean) / truth.size
        }
        println("Schwünge: ${report.turns.size}, schlechteste Abweichung Dauer $wd Radius $wr Lage $wl, im Mittel Radius $biasRadius Lage $biasLean")
        // Schwellen wie iOS, seit den gleichmäßigen Ausgabepunkten (Verfahren 5)
        assertTrue(wd <= 0.06, "Dauer $wd s")
        assertTrue(wr <= 0.12, "Radius ${wr * 100} %")
        assertTrue(wl <= 2, "Kurvenlage $wl°")
        // Glättungsverlust zurückgerechnet (wie iOS Build 24): im Mittel höchstens 3 % und 0,4°
        assertTrue(abs(biasRadius) <= 0.03, "Radius im Mittel ${biasRadius * 100} %")
        assertTrue(abs(biasLean) <= 0.4, "Kurvenlage im Mittel $biasLean°")
    }

    /** Der Glättungsverlust bei Schwungfrequenz (0,5 Hz) ist fast weg, Rauschen bei 8 Hz bleibt gedämpft. */
    @Test
    fun restoredSmoothingKeepsThePeak() {
        val dt = 0.04
        fun amplitude(hz: Double, smooth: (DoubleArray) -> DoubleArray): Double {
            val y = smooth(DoubleArray(1000) { sin(2 * PI * hz * it * dt) })
            return (300 until 700).maxOf { abs(y[it]) }
        }
        val plain = { x: DoubleArray -> TurnSegmentation.boxMean(x, 4) }
        assertTrue(amplitude(0.5, plain) < 0.96)
        assertTrue(amplitude(0.5) { TurnSegmentation.restored(it, plain) } > 0.995)
        assertTrue(amplitude(8.0) { TurnSegmentation.lowPass(it, 1.5, dt) } < 0.01)
    }

    @Test
    fun outputIsUniform() {
        val s = loaded.third.samples
        for (i in 1 until s.size) assertTrue(abs(s[i].t - s[i - 1].t - 0.04) < 1e-9)
    }

    /** Raster aus ungleichmäßigen Punkten: Kreisbahn wird getroffen, Lage nimmt bei q/−q den kurzen Weg. */
    @Test
    fun resampleInterpolatesOnTheTrack() {
        val r = 15.0
        fun sample(t: Double, flip: Boolean): FusedRun.Sample {
            val k = if (flip) -1.0 else 1.0
            return FusedRun.Sample(
                t, r * cos(t), r * sin(t), -t, -r * sin(t), r * cos(t), -1.0,
                Quaternion(0.0, 0.0, k * sin(t / 2), k * cos(t / 2)), 1.0, 1.0, 1.0, 0.0,
            )
        }
        val steps = doubleArrayOf(0.05, 0.03, 0.002, 0.04)
        val input = ArrayList<FusedRun.Sample>()
        var t = 0.0
        while (t < 4) { val i = input.size; input += sample(t, i % 3 == 0); t += steps[i % 4] }
        val out = FusionEngine.resample(input, 25.0)
        assertTrue(out.size > 95)
        for ((k, s) in out.withIndex()) {
            assertTrue(abs(s.t - k * 0.04) < 1e-9)
            assertTrue(abs(s.east - r * cos(s.t)) < 1e-4 && abs(s.north - r * sin(s.t)) < 1e-4)
            assertTrue(abs(s.horizontalSpeed - r) < 0.01)
            assertTrue(abs(abs(s.attitude.z * sin(s.t / 2) + s.attitude.w * cos(s.t / 2)) - 1) < 1e-6)
        }
        assertEquals(1, FusionEngine.resample(input.take(1), 25.0).size)
    }

    @Test
    fun symmetricRunIsBalanced() {
        val report = loaded.first
        assertTrue(abs(report.leanSymmetry ?: 99.0) < 2)
        assertTrue(abs(report.radiusSymmetry ?: 99.0) < 1.5)
        assertTrue(abs(report.durationSymmetry ?: 99.0) < 0.1)
        assertTrue(abs(report.leftCount - report.rightCount) <= 1)
        assertTrue((report.rhythm ?: 0.0) > 85)
        assertTrue(report.strongShare > 0.8)
        assertTrue(report.leanTrack.size > 1000)
    }

    @Test
    fun crossCheckAndLoadsArePlausible() {
        val main = loaded.first.turns.drop(2).dropLast(2)
        assertTrue(main.all { !it.uncertain })
        assertTrue(main.all { abs(it.peakG - 1.5) < 0.25 })
        assertTrue(main.all { it.slope > 10 && it.slope < 25 })
        assertTrue(main.all { it.distance > 15 && it.distance < 40 })
    }

    /** Halt mitten in einem Schwung: der erste Schwung danach beginnt beim Losfahren. */
    @Test
    fun firstTurnAfterAHaltStartsWhenMoving() {
        val lambda = 30.0
        val dt = 0.04
        val tStop = 9.0
        val tGo = tStop + 3 + 4
        fun speed(t: Double) = when {
            t < tStop -> 10.0
            t < tStop + 3 -> 10 * (tStop + 3 - t) / 3
            t < tGo -> 0.0
            t < tGo + 4 -> 10 * (t - tGo) / 4
            else -> 10.0
        }
        val samples = ArrayList<FusedRun.Sample>()
        var sPath = 0.0
        var e = 0.0
        var n = 0.0
        for (i in 0..(30 / dt).toInt()) {
            val t = i * dt
            val v = speed(t)
            val psi = sin(2 * PI * sPath / lambda)
            samples += FusedRun.Sample(t, e, n, 0.0, v * sin(psi), v * cos(psi), 0.0, Quaternion(0.0, 0.0, 0.0, 1.0), 1.0, 1.0, 1.0, v)
            sPath += v * dt; e += v * sin(psi) * dt; n += v * cos(psi) * dt
        }
        val run = FusedRun(0.0, LocalFrame(47.0, 10.3, 2000.0), samples, FusedRun.Quality())
        val report = TurnSegmentation.analyze(run)
        assertTrue(report.turns.none { it.start < tStop + 3 && it.end > tGo }, "Schwung über den Halt")
        val before = report.turns.last { it.end <= tStop + 3 }
        val first = report.turns.first { it.start >= tStop + 1 }
        assertEquals(before.direction, first.direction)
        val expected = sqrt(7.5 / 1.25) - 1.2
        assertTrue(abs(first.start - (tGo + 1.2)) <= 0.2, "Beginn ${first.start - tGo} s nach dem Losfahren")
        assertTrue(abs(first.duration - expected) <= 0.2, "Dauer ${first.duration} s statt $expected s")
    }

    @Test
    fun filtersBehave() {
        val dt = 0.04
        val x = DoubleArray(500) { i -> 1 + sin(2 * PI * 0.3 * i * dt) + 0.5 * sin(2 * PI * 8 * i * dt) }
        val y = TurnSegmentation.filtfilt(x, 1.5, dt)
        for (i in 100 until 400) assertTrue(abs(y[i] - (1 + sin(2 * PI * 0.3 * i * dt))) < 0.05)
        assertEquals(listOf(1.5, 2.0, 3.0, 4.0, 4.5), TurnSegmentation.boxMean(doubleArrayOf(1.0, 2.0, 3.0, 4.0, 5.0), 1).toList())
    }

    /** Höhenmodell: Kachel-IDs, Verzeichnis-Suche im echten Ischgl-Paket, Hangneigung je Schwung. */
    @Test
    fun terrainTilesAndSlopePerTurn() {
        assertEquals(0, TerrainTiles.tileID(0, 0, 0))
        assertEquals(1, TerrainTiles.tileID(1, 0, 0))
        assertEquals(2, TerrainTiles.tileID(1, 0, 1))
        assertEquals(3, TerrainTiles.tileID(1, 1, 1))
        assertEquals(4, TerrainTiles.tileID(1, 1, 0))
        assertEquals(5, TerrainTiles.tileID(2, 0, 0))
        val file = File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl/ischgl.terrain.pmtiles")
        val seen = ArrayList<ByteArray>()
        // Auf der JVM gibt es keinen WebP-Dekoder: Kachel nur finden und als flache Fläche zurückgeben
        val tiles = TerrainTiles.load(file) { bytes ->
            seen += bytes
            TerrainTiles.Image(4, 4, IntArray(16) { (128 shl 16) or (0 shl 8) })   // 128·256 − 32768 = 0 m … + 2000 m:
        }
        assertNotNull(tiles)
        assertNotNull(tiles.elevation(46.982448, 10.3191))
        assertTrue(String(seen.first(), 0, 4) == "RIFF" && String(seen.first(), 8, 4) == "WEBP", "Kachel ist WebP")
        assertNull(tiles.elevation(48.2, 16.4))
        // Schwünge bekommen die Hangneigung, wenn ein Modell da ist (hier eine schiefe Ebene, 20°)
        val plane = ElevationModel { lat, _ -> -(lat - 46.97) * 111_195 * kotlin.math.tan(20 * PI / 180) + 2500 }
        val report = TurnSegmentation.analyze(loaded.third, terrain = plane)
        assertTrue(report.turns.all { it.terrainSlope != null && abs(it.terrainSlope!! - 20) < 0.5 })
        assertTrue((report.averageTerrainSlope ?: 0.0) > 0)
    }
}
