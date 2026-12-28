package com.greg.skitracker.core.band

import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.ImuSample
import com.greg.skitracker.core.sensors.Quaternion
import com.greg.skitracker.core.sensors.Vector3
import java.io.File
import java.nio.file.Files
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Zwei Geräte spüren dieselbe erfundene Bewegung; Uhren, Laufzeit und Aussetzer sind bekannt. */
class BandAnalysisTest {
    private val dir: File = Files.createTempDirectory("band").toFile()

    @AfterTest fun clean() { dir.deleteRecursively() }

    private val start = 1_798_000_000.0

    /** Bewegung: 15 s Stand, danach Stöße zu unregelmäßigen Zeiten, Kippen ± 20° (vor, zurück) und Drehen um die Senkrechte. */
    private class Motion(val duration: Double, val lead: Double = 0.0, still: Boolean = false, val stands: ((Double) -> Double)? = null) {
        private val hits = Random(7).let { r -> generateSequence(16.0) { it + 0.4 + r.nextDouble() * 1.2 }.takeWhile { it < duration }.toList() }.let { if (still) emptyList() else it }
        private fun hit(t: Double) = hits.sumOf { h -> val d = t - h; if (d in 0.0..0.6) 1.5 * exp(-d / 0.06) else 0.0 }
        fun g(t: Double) = 1 + hit(t)
        fun lean(t: Double) = if (stands != null) stands.invoke(t) * PI / 180 else if (t < 15) 0.0 else 20.0 * sin(2 * PI * (t - 15) / 8) * PI / 180
        fun leanRate(t: Double) = (lean(t + 0.005) - lean(t - 0.005)) / 0.01
        private fun turnRate(t: Double) = if (t < 15 || stands != null) 0.0 else 0.8 * sin(2 * PI * (t - 15) / 7.3) + 0.4 * sin(2 * PI * (t - 15) / 3.1)
        fun legTurn(t: Double) = turnRate(t)
        fun chestTurn(t: Double) = turnRate(t + lead)
    }

    private class Setup(
        val latency: Double = 0.18, val drift: Double = 40e-6, val offset: Double = -3600.0, val jitter: Double = 0.04,
        val hole: ClosedFloatingPointRange<Double>? = null, val withCounter: Boolean = true, val gyroSign: Double = 1.0, val mount: Double = 0.0,
    )

    private fun write(m: Motion, s: Setup): Pair<File, File> {
        val random = Random(3)
        val imu = File(dir, "a.skimotion")
        imu.outputStream().use { out ->
            out.write(ImuFileCodec.encodeHeader(ImuFileCodec.Header(sampleRate = 100.0, startDate = start)))
            var second = 0
            while (second < m.duration) {
                val samples = (0 until 100).map { k ->
                    val t = second + k / 100.0
                    ImuSample(5000 + t, Vector3(0.0, 0.0, -m.g(t)), Vector3(0.0, 0.0, m.chestTurn(t)), Quaternion.IDENTITY)
                }
                out.write(ImuFileCodec.encodeBlock(ImuBatch(start + second + 0.99, 5000 + second + 0.99, samples)))
                second++
            }
        }
        val band = File(dir, "a.skiband")
        val w = BandFileWriter(band)
        w.event((start * 1000).toLong(), "verbunden")
        var counter = 100L
        var t = 0.5
        while (t < m.duration - 1) {
            val end = t + 0.09
            val phone = start + end + s.latency + random.nextDouble() * s.jitter
            val clock = start + end + s.offset - s.drift * end
            counter++
            if (s.hole == null || t !in s.hole) for (sensor in listOf(BandSensor.ACCELERATION, BandSensor.GYROSCOPE)) {
                val v = ShortArray(30)
                for (k in 0 until 10) {
                    val at = t + k * 0.01
                    val l = m.lean(at)
                    // Display nach vorne: Beim Neigen nach vorne zeigt z nach unten.
                    val up = Vector3(cos(l), 0.0, -sin(l))
                    val x = (if (sensor == BandSensor.ACCELERATION) up * (m.g(at) / BandSensor.ACCELERATION_G)
                    else (up * m.legTurn(at) + Vector3(0.0, -m.leanRate(at), 0.0) + Vector3(0.01, -0.01, 0.005)) * (s.gyroSign / BandSensor.GYROSCOPE_RAD))
                        .let { val a = s.mount * PI / 180; Vector3(it.x, it.y * cos(a) + it.z * sin(a), it.z * cos(a) - it.y * sin(a)) }
                    v[k * 3] = x.x.roundToInt().toShort(); v[k * 3 + 1] = x.y.roundToInt().toShort(); v[k * 3 + 2] = x.z.roundToInt().toShort()
                }
                w.packet(BandPacket(sensor, Math.round(clock * 1000), Math.round(phone * 1000), Math.round(phone * 1000) + 2, if (s.withCounter) counter else null, v))
            }
            t += 0.1
        }
        w.close()
        return band to imu
    }

    private fun run(m: Motion, s: Setup) = write(m, s).let { (b, i) -> assertNotNull(BandAnalyzer().analyze(b, i)) }

    @Test
    fun findsRateDelayAndClockDrift() {
        val r = run(Motion(400.0), Setup()).report
        assertTrue(abs(r.accelerationRate - 100) < 0.5, "${r.accelerationRate}")
        assertTrue(abs(r.gyroscopeRate - 100) < 0.5)
        assertEquals(0, r.gaps.size)
        assertEquals(0, r.lostPackets)
        val sync = assertNotNull(r.sync)
        assertTrue(sync.reliable, "$sync")
        assertTrue(abs(sync.delayMedian - 0.20) < 0.015, "${sync.delayMedian}")
        assertTrue(sync.spread <= 0.01)
        assertTrue(abs(assertNotNull(r.clockDrift) - 0.144) < 0.03, "${r.clockDrift}")
        assertTrue(abs(assertNotNull(r.restG) - 1) < 0.01)
        assertEquals(BandReport.Grade.GOOD, r.overall)
    }

    @Test
    fun findsLongDelayOfABandThatSendsInBulk() {
        val s = assertNotNull(run(Motion(120.0), Setup(latency = 3.4, jitter = 0.5)).report.sync)
        assertTrue(s.reliable)
        assertTrue(abs(s.delayMedian - 3.65) < 0.05, "${s.delayMedian}")
    }

    @Test
    fun reportsGapsAndLostPackets() {
        val r = run(Motion(200.0), Setup(hole = 100.0..112.0)).report
        assertEquals(1, r.gaps.size)
        assertTrue(abs(r.gaps[0].length - 12) < 0.3, "${r.gaps[0].length}")
        assertTrue(abs(r.gaps[0].time - (start + 100)) < 0.5)
        assertTrue(assertNotNull(r.lostPackets) in 119..121, "${r.lostPackets}")
        assertEquals(BandReport.Grade.POOR, r.gapGrade)
        assertNull(run(Motion(60.0), Setup(withCounter = false)).report.lostPackets)
    }

    @Test
    fun withoutShocksTheSyncIsNotTrusted() {
        val r = run(Motion(120.0, still = true), Setup()).report
        assertFalse(r.sync?.reliable ?: false)
        assertEquals(BandReport.Grade.POOR, r.syncGrade)
    }

    @Test
    fun worksWithoutPhoneData() {
        val (band, _) = write(Motion(60.0), Setup())
        val r = assertNotNull(BandAnalyzer().analyze(band, null))
        assertFalse(r.report.hasPhone)
        assertNull(r.report.sync)
        assertTrue(r.signals.lean.any { !it.isNaN() })
    }

    @Test
    fun leanHasTheRightSignAndSize() {
        val m = Motion(200.0)
        val r = run(m, Setup())
        assertTrue(r.report.hasNeutral)
        val s = r.signals
        var worst = 0.0
        for (t in 20 until 190) worst = maxOf(worst, abs(s.lean[((start + t - s.start) * s.rate).toInt()] - m.lean(t.toDouble()) * 180 / PI))
        assertTrue(worst < 3, "$worst")
        val section = BandAnalyzer().section(s, start + 20, start + 190)
        assertTrue(abs(section.forwardShare - section.backwardShare) < 0.05)
        assertTrue(section.leanChanges in 40..44, "${section.leanChanges}")
        val flipped = BandAnalyzer().section(s, start + 25, start + 27, flipped = true)
        val normal = BandAnalyzer().section(s, start + 25, start + 27)
        assertEquals(normal.forwardShare, flipped.backwardShare)
    }

    @Test
    fun findsTheFrontOfTheLegWhenTheBandSitsSideways() {
        for (mount in listOf(-65.0, 0.0, 65.0)) {
            val m = Motion(120.0)
            val r = run(m, Setup(mount = mount))
            assertTrue(abs(assertNotNull(r.report.mountAngle) - mount) < 8, "$mount: ${r.report.mountAngle}")
            val s = r.signals
            var worst = 0.0
            for (t in 20 until 110) worst = maxOf(worst, abs(s.lean[((start + t - s.start) * s.rate).toInt()] - m.lean(t.toDouble()) * 180 / PI))
            assertTrue(worst < 4, "$mount: $worst")
        }
    }

    @Test
    fun everyQuietStandCountsTheSame() {
        // 20 s bei 0°, danach zwei kurze Stände bei 10° und 5°
        fun ramp(t: Double, from: Double, a: Double, b: Double) = a + (b - a) * ((t - from) / 0.5).coerceIn(0.0, 1.0)
        val r = run(Motion(40.0, still = true, stands = { t -> if (t < 20) 0.0 else if (t < 28) ramp(t, 20.0, 0.0, 10.0) else ramp(t, 28.0, 10.0, 5.0) }), Setup())
        assertTrue(abs(assertNotNull(r.report.neutralSpread) - 10) < 1.5, "${r.report.neutralSpread}")
        assertTrue(r.report.neutralUnsure)
        assertTrue(abs(r.signals.lean[1000] + 5) < 1.5, "${r.signals.lean[1000]}")
    }

    @Test
    fun correctsAnInvertedGyroscope() {
        val normal = run(Motion(200.0), Setup()).report
        assertTrue(assertNotNull(normal.axisAgreement) > 0.8, "${normal.axisAgreement}")
        val inverted = run(Motion(200.0), Setup(gyroSign = -1.0))
        assertTrue(assertNotNull(inverted.report.axisAgreement) < -0.8)
        assertFalse(inverted.report.axesDisagree)
        assertTrue(assertNotNull(BandAnalyzer().section(inverted.signals, start + 20, start + 190).twistP95) < 5)
    }

    @Test
    fun tellsWhoTurnsFirst() {
        val same = run(Motion(200.0), Setup()).let { BandAnalyzer().section(it.signals, start + 20, start + 190) }
        assertTrue(abs(assertNotNull(same.upperBodyLead)) <= 0.05, "${same.upperBodyLead}")
        assertTrue(assertNotNull(same.twistP95) < 5, "${same.twistP95}")
        val early = run(Motion(200.0, lead = 0.4), Setup()).let { BandAnalyzer().section(it.signals, start + 20, start + 190) }
        assertTrue(abs(assertNotNull(early.upperBodyLead) - 0.4) <= 0.06, "${early.upperBodyLead}")
        assertTrue(assertNotNull(early.twistP95) > 10, "${early.twistP95}")
    }
}
