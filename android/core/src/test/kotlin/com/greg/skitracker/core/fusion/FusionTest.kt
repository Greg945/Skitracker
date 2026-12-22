package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.FusedRunCSVExporter
import com.greg.skitracker.core.analysis.FusedRunGPXExporter
import com.greg.skitracker.core.analysis.TurnSegmentation
import com.greg.skitracker.core.geo.LocalFrame
import com.greg.skitracker.core.replay.ReplayLog
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.QuaternionConvention
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.sensors.Vector3
import com.greg.skitracker.core.tracking.TrackingEngine
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Sensorfusion gegen die synthetische Abfahrt mit bekannter Wahrheit (`ischgl_fusion_demo`), Gegenstück zu
 * `FusionTests.swift` mit denselben Schwellen.
 */
class FusionTest {
    data class TruthPose(
        val t: Double, val lat: Double, val lon: Double, val alt: Double, val vE: Double, val vN: Double,
        val roll: Double, val pitch: Double, val yaw: Double,
    )

    class Demo(val log: ReplayLog, val poses: List<TruthPose>, val turns: List<Triple<Double, Double, Double>>) {
        val locations = log.entries.mapNotNull { (it.event as? SensorEvent.Location)?.reading }
        val altitudes = log.entries.mapNotNull { (it.event as? SensorEvent.Altitude)?.reading }
        val batches = log.entries.mapNotNull { (it.event as? SensorEvent.Imu)?.batch }
        val start get() = log.header.startDate

        fun truth(t: Double): TruthPose {
            val i = min(max(floor(t * 10).toInt(), 0), poses.size - 2)
            val a = poses[i]
            val b = poses[i + 1]
            val f = (t - a.t) / (b.t - a.t)
            fun l(x: Double, y: Double) = x + (y - x) * f
            return TruthPose(t, l(a.lat, b.lat), l(a.lon, b.lon), l(a.alt, b.alt), l(a.vE, b.vE), l(a.vN, b.vN), l(a.roll, b.roll), l(a.pitch, b.pitch), a.yaw)
        }

        fun input(tuning: FusionTuning = FusionTuning.standard, every: Int = 1, run: ClosedFloatingPointRange<Double> = 20.0..140.0, imuFrom: Double? = null): FusionInput? {
            var thinned: List<ImuBatch> = if (every == 1) batches else batches.map { b -> b.copy(samples = b.samples.filterIndexed { i, _ -> i % every == 0 }) }
            if (imuFrom != null) thinned = thinned.mapNotNull { b ->
                val c = b.copy(samples = b.samples.filter { b.timestamp + (it.uptime - b.anchorUptime) >= start + imuFrom })
                if (c.samples.isEmpty()) null else c
            }
            return FusionInput.make(locations, altitudes, thinned, start + run.start, start + run.endInclusive, tuning)
        }
    }

    companion object {
        private val demos = mutableMapOf<String, Demo>()

        fun loadDemo(file: String = "ischgl_fusion_demo.skireplay"): Demo = demos.getOrPut(file) {
            val log = Fixtures.replay(file)
            val poses = ArrayList<TruthPose>()
            val turns = ArrayList<Triple<Double, Double, Double>>()
            for (line in Fixtures.file(file).readLines()) {
                if (!line.contains("\"truth")) continue
                val o = Json.parseToJsonElement(line).jsonObject
                fun d(k: String) = o[k]?.jsonPrimitive?.double ?: 0.0
                when (o["type"]?.jsonPrimitive?.content) {
                    "truthPose" -> poses += TruthPose(d("t"), d("lat"), d("lon"), d("alt"), d("vE"), d("vN"), d("roll"), d("pitch"), d("yaw"))
                    "truthTurn" -> turns += Triple(d("t"), d("end"), d("lean"))
                }
            }
            Demo(log, poses, turns)
        }
    }

    data class Errors(
        val horizontalRMS: Double, val horizontalMax: Double, val outageMax: Double, val speedRMS: Double,
        val tiltMax: Double, val yawMax: Double, val settleMax: Double, val first: Double, val last: Double,
    )

    private fun errors(
        run: FusedRun, demo: Demo, input: FusionInput, from: Double = 5.0, to: Double = 148.0,
        outage: ClosedFloatingPointRange<Double> = 70.0..80.0, settle: Double? = null, attitude: Boolean = true,
    ): Errors {
        val offset = input.startDate - demo.start
        val h = ArrayList<Double>(); val out = ArrayList<Double>(); val speed = ArrayList<Double>()
        val tilt = ArrayList<Double>(); val yaw = ArrayList<Double>(); val early = ArrayList<Double>()
        for (s in run.samples) {
            val t = s.t + offset
            if (settle != null && t >= settle && t < settle + 5) {
                val tr = demo.truth(t)
                val p = run.frame.enu(tr.lat, tr.lon, tr.alt)
                early += hypot(s.east - p.e, s.north - p.n)
            }
            if (t < from || t > to) continue
            val tr = demo.truth(t)
            val p = run.frame.enu(tr.lat, tr.lon, tr.alt)
            val e = hypot(s.east - p.e, s.north - p.n)
            if (t in outage) out += e else h += e
            speed += abs(s.horizontalSpeed - hypot(tr.vE, tr.vN))
            if (!attitude) continue
            val a = SO3.euler(SO3.matrix(s.attitude))
            tilt += max(abs(a.roll * 180 / PI - tr.roll), abs(a.pitch * 180 / PI - tr.pitch))
            var dy = abs(a.yaw * 180 / PI - tr.yaw) % 360
            if (dy > 180) dy = 360 - dy
            yaw += dy
        }
        fun rms(v: List<Double>) = sqrt(v.sumOf { it * it } / max(v.size, 1))
        return Errors(
            if (h.isEmpty()) Double.POSITIVE_INFINITY else rms(h), h.maxOrNull() ?: Double.POSITIVE_INFINITY,
            out.maxOrNull() ?: Double.POSITIVE_INFINITY, rms(speed), tilt.maxOrNull() ?: 0.0, yaw.maxOrNull() ?: 0.0,
            early.maxOrNull() ?: Double.POSITIVE_INFINITY,
            (run.samples.firstOrNull()?.t ?: 0.0) + offset, (run.samples.lastOrNull()?.t ?: 0.0) + offset,
        )
    }

    private fun expectTargets(e: Errors, label: String, outage: Boolean = true, attitude: Boolean = true) {
        assertTrue(e.horizontalRMS <= 3, "$label: horizontal RMS ${e.horizontalRMS}")
        assertTrue(e.horizontalMax <= 5, "$label: horizontal max ${e.horizontalMax}")
        if (outage) assertTrue(e.outageMax <= 3, "$label: 10-s-Ausfall max ${e.outageMax}")
        assertTrue(e.speedRMS <= 0.2, "$label: Tempo RMS ${e.speedRMS}")
        if (attitude) {
            assertTrue(e.tiltMax <= 3.5, "$label: Roll/Pitch max ${e.tiltMax}")
            assertTrue(e.yawMax <= 5, "$label: Yaw max ${e.yawMax}")
        }
    }

    private val demoRun: Pair<FusionInput, FusedRun> by lazy {
        val input = loadDemo().input()!!
        input to FusionEngine.fuse(input)!!
    }

    @Test
    fun demoRunMeetsAccuracyTargets() {
        val demo = loadDemo()
        val (input, run) = demoRun
        assertEquals(QuaternionConvention.DEVICE_TO_REFERENCE, input.convention)
        val e = errors(run, demo, input)
        println("Fusion Demo: $e ${run.quality}")
        expectTargets(e, "Demo")
        assertTrue(run.quality.gpsRejected >= 2)
        assertTrue(!run.quality.attitudeUncertain)
        assertTrue(run.quality.medianHorizontalSigma > 0)
        val dt = (run.samples.last().t - run.samples.first().t) / (run.samples.size - 1)
        assertTrue(abs(dt - 0.04) < 0.005)
        var d = abs(run.quality.initialYawDeg - 297) % 360
        if (d > 180) d = 360 - d
        assertTrue(d <= 30, "Startrichtung ${run.quality.initialYawDeg}°")
    }

    @Test
    fun appleAttitudeIsAtLeastAsGoodAsGyroAndWorksAt50Hz() {
        val demo = loadDemo()
        fun variant(source: FusionTuning.AttitudeSource, every: Int): Errors {
            val t = FusionTuning(attitudeSource = source)
            val input = demo.input(t, every)!!
            return errors(FusionEngine.fuse(input, t)!!, demo, input)
        }
        val a = errors(demoRun.second, demo, demoRun.first)
        val b = variant(FusionTuning.AttitudeSource.GYRO, 1)
        assertTrue(a.horizontalRMS <= b.horizontalRMS + 0.3)
        assertTrue(a.tiltMax <= b.tiltMax + 0.5)
        assertTrue(variant(FusionTuning.AttitudeSource.APPLE, 2).horizontalRMS <= 3)
    }

    @Test
    fun liveLeanMatchesTruthAfterCorrection() {
        val demo = loadDemo()
        val ratio = assertNotNull(demoRun.second.quality.bodyTurnRatio)
        assertTrue(ratio > 2 && ratio < 3.2, "Verhältnis $ratio")
        fun meanError(ratio: Double?): Pair<Double, Double> {
            val engine = TrackingEngine()
            if (ratio != null) engine.addBodyTurnRatio(ratio)
            for (e in demo.log.entries) engine.process(e.event)
            val points = engine.drainPoints()
            val errors = demo.turns.mapNotNull { (a, b, lean) ->
                points.filter { val t = it.timestamp - demo.start; t >= a && t <= b + 0.5 }
                    .mapNotNull { it.motion?.lean }.map { abs(it) }.maxOrNull()?.let { it - lean }
            }
            val sorted = errors.sorted()
            return errors.sumOf { abs(it) } / max(errors.size, 1) to (if (sorted.isEmpty()) Double.POSITIVE_INFINITY else sorted[sorted.size / 2])
        }
        val corrected = meanError(ratio)
        val raw = meanError(null)
        println("Live-Kurvenlage: Verhältnis $ratio mit $corrected ohne $raw")
        assertTrue(corrected.first <= 4 && abs(corrected.second) <= 5, "mit Ausgleich $corrected")
        assertTrue(raw.first > 15, "ohne Ausgleich $raw")
    }

    @Test
    fun imuCrossCheckAgreesWithPathLean() {
        val run = demoRun.second
        assertTrue(run.samples.count { it.imuForceLateral != null } > run.samples.size / 2)
        val report = TurnSegmentation.analyze(run)
        assertTrue(report.turns.size >= 48, "${report.turns.size} Schwünge")
        assertTrue(report.turns.all { it.forceFromImu })
        assertEquals(0, report.turns.count { it.uncertain })
        val worst = report.turns.maxOfOrNull { abs(it.forceLean - it.peakLean) } ?: Double.POSITIVE_INFINITY
        assertTrue(worst < 6, "Querkraft weicht bis $worst° ab")
    }

    @Test
    fun runStartingInMotionConverges() {
        val demo = loadDemo()
        val input = demo.input(imuFrom = 25.6)!!
        val imuStart = input.imu[0].t + input.startDate - demo.start
        val zupt = FusionEngine.zuptAllowed(input, FusionEngine.staticMask(input.imu, FusionTuning.standard), FusionTuning.standard)
        val ini = FusionEngine.initialize(input, zupt, FusionTuning.standard)
        assertTrue(!ini.standstill && ini.i0 == 0)
        assertTrue(abs(hypot(ini.v0.x, ini.v0.y) - 5) < 1, "Starttempo ${ini.v0}")
        val run = FusionEngine.fuse(input)!!
        val e = errors(run, demo, input, from = imuStart + 5, settle = imuStart)
        assertTrue(abs(e.first - imuStart) < 0.5, "Bahn beginnt bei ${e.first} s")
        assertTrue(e.settleMax <= 5, "erste 5 s max ${e.settleMax}")
        expectTargets(e, "Start in Fahrt")
    }

    @Test
    fun chairliftBeforeRunIsNoStandstill() {
        val demo = loadDemo("ischgl_fusion_lift.skireplay")
        val input = demo.input(run = 40.0..160.0)!!
        val offset = input.startDate - demo.start
        val mask = FusionEngine.staticMask(input.imu, FusionTuning.standard)
        val zupt = FusionEngine.zuptAllowed(input, mask, FusionTuning.standard)
        val lift = input.imu.indices.filter { input.imu[it].t + offset < 38 }
        assertTrue(lift.count { mask[it] }.toDouble() / lift.size > 0.8, "IMU-Stillstand im Lift")
        assertEquals(0, lift.count { zupt[it] }, "ZUPT im Lift")
        val ini = FusionEngine.initialize(input, zupt, FusionTuning.standard)
        assertTrue(!ini.standstill)
        assertTrue(abs(hypot(ini.v0.x, ini.v0.y) - 3) < 1, "Starttempo ${ini.v0}")
        val run = FusionEngine.fuse(input)!!
        val imuStart = input.imu[0].t + offset
        val e = errors(run, demo, input, from = imuStart + 5, to = 168.0, outage = 90.0..100.0, settle = imuStart)
        assertTrue(e.settleMax <= 5, "erste 5 s max ${e.settleMax}")
        expectTargets(e, "Sessellift")
    }

    @Test
    fun segmentAfterRepositionConverges() {
        val demo = loadDemo()
        val base = demo.input()!!
        val offset = base.startDate - demo.start
        val rot = SO3.exp(Vector3(PI / 2, 0.0, 0.0))
        val q = SO3.quaternion(rot)
        val input = base.copy(imu = base.imu.map {
            if (it.t + offset > 90) it.copy(q = it.q * q, f = rot.transpose * it.f, w = rot.transpose * it.w) else it
        })
        val run = FusionEngine.fuse(input)!!
        assertEquals(1, run.quality.repositions.size)
        val e = errors(run, demo, input, from = 95.0, settle = 90.0, attitude = false)
        assertTrue(e.settleMax <= 5, "erste 5 s max ${e.settleMax}")
        assertTrue(e.last > 145, "Teilstück fehlt (Bahn endet bei ${e.last} s)")
        expectTargets(e, "Umgesteckt", outage = false, attitude = false)
    }

    @Test
    fun shortPieceBeforeRepositionIsKept() {
        val demo = loadDemo()
        val base = demo.input()!!
        val offset = base.startDate - demo.start
        val input = base.copy(imu = base.imu.map {
            if (it.t + offset <= 12) return@map it
            val u = min(1.0, it.t + offset - 12)
            val rot = SO3.exp(Vector3(PI / 2 * u, 0.0, 0.0))
            it.copy(
                q = it.q * SO3.quaternion(rot), f = rot.transpose * it.f,
                w = rot.transpose * it.w + if (u < 1) Vector3(PI / 2, 0.0, 0.0) else Vector3.ZERO,
            )
        })
        val run = FusionEngine.fuse(input)!!
        assertEquals(1, run.quality.detectedRepositions?.size)
        assertTrue(run.quality.repositions.isEmpty())
        assertTrue(run.samples.first().t - input.imu.first().t < 0.5)
        val maxGap = run.samples.zipWithNext { a, b -> b.t - a.t }.max()
        assertTrue(maxGap < 0.1, "Lücke $maxGap s")
        expectTargets(errors(run, demo, input, attitude = false), "Früh umgesteckt", attitude = false)
    }

    @Test
    fun shortPiecesJoinTheShorterNeighbour() {
        val merged = FusionEngine.mergeShortPieces(listOf(0.0, 18.0, 52.0, 118.0, 136.0, 145.0, 216.0, 224.0), 20.0)
        assertTrue(merged.first() == 0.0 && merged.last() == 224.0)
        assertTrue(merged.zipWithNext { a, b -> b - a }.all { it >= 20 }, "$merged")
        assertTrue(118.0 in merged || 136.0 in merged)
        assertEquals(listOf(0.0, 12.0), FusionEngine.mergeShortPieces(listOf(0.0, 12.0), 20.0))
    }

    @Test
    fun persistentGpsJumpIsEventuallyAccepted() {
        val base = loadDemo().input()!!
        val input = base.copy(gnss = base.gnss.map { if (it.t > 120) it.copy(position = it.position + Vector3(80.0, 0.0, 0.0)) else it })
        val run = FusionEngine.fuse(input)!!
        assertTrue(run.quality.gpsRejected >= 5)
        assertTrue(abs(run.samples.last().east - input.gnss.last().position.x) < 15)
    }

    @Test
    fun rotationsAndFrames() {
        val phi = Vector3(0.3, -0.2, 1.1)
        val r = SO3.exp(phi)
        assertTrue((SO3.log(r) - phi).length < 1e-9)
        assertTrue((SO3.matrix(SO3.quaternion(r)) * Vector3(1.0, 2.0, 3.0) - r * Vector3(1.0, 2.0, 3.0)).length < 1e-9)
        val e = SO3.euler(SO3.rotZ(0.4) * SO3.exp(Vector3(0.1, 0.0, 0.0)))
        assertTrue(abs(e.yaw - 0.4) < 1e-9 && abs(e.roll - 0.1) < 1e-9)
        val frame = LocalFrame(46.97, 10.3, 2500.0)
        val enu = frame.enu(46.98, 10.31, 2400.0)
        val back = frame.geodetic(enu.e, enu.n, enu.u)
        assertTrue(abs(back.latitude - 46.98) < 1e-9 && abs(back.longitude - 10.31) < 1e-9 && abs(back.altitude - 2400) < 1e-4)
        assertTrue(abs(enu.n - 1112) < 5)
        val a = Matrix(2, 2, doubleArrayOf(4.0, 1.0, 1.0, 3.0))
        val inv = a.inverse!!
        assertTrue(abs((a * inv)[0, 0] - 1) < 1e-12 && abs((a * inv)[0, 1]) < 1e-12)
        val x = Matrix.solveSPD(a, Matrix(2, 1, doubleArrayOf(1.0, 2.0)))!!
        assertTrue(abs(4 * x.data[0] + x.data[1] - 1) < 1e-12)
    }

    @Test
    fun standstillPredictionDoesNotDrift() {
        val g = 9.806
        val f = Eskf(g, FusionTuning.standard)
        val dt = 0.01
        repeat(1000) {
            val dv = Vector3(0.0, 0.0, g * dt)
            f.predict(Vector3.ZERO, dv, dv * (0.5 * dt), dt)
        }
        assertTrue(f.p.length < 1e-6)
        assertTrue(f.P[0, 0] > 0)
        val before = f.P[0, 0]
        val r = f.update(doubleArrayOf(2.0, 0.0, 0.0), Eskf.hPosition, Matrix.diagonal(4.0, 4.0, 9.0), true)
        assertNotNull(r.dx)
        assertTrue(f.p.x > 0 && f.p.x < 2)
        assertTrue(f.P[0, 0] < before)
        assertEquals(null, f.update(doubleArrayOf(500.0, 0.0, 0.0), Eskf.hPosition, Matrix.diagonal(4.0, 4.0, 9.0), true).dx)
    }

    @Test
    fun staticDetectionAndReposition() {
        val input = loadDemo().input()!!
        val mask = FusionEngine.staticMask(input.imu, FusionTuning.standard)
        val standing = input.imu.indices.filter { input.imu[it].t > 2 && input.imu[it].t < 18 }
        val riding = input.imu.indices.filter { input.imu[it].t > 40 && input.imu[it].t < 60 }
        assertTrue(standing.count { mask[it] }.toDouble() / standing.size > 0.9)
        assertEquals(0, riding.count { mask[it] })
        assertTrue(FusionEngine.repositionTimes(input, FusionTuning.standard).isEmpty())
        val tilt = SO3.quaternion(SO3.exp(Vector3(PI / 2, 0.0, 0.0)))
        val turned = input.copy(imu = input.imu.map { if (it.t > 100) it.copy(q = it.q * tilt) else it })
        val splits = FusionEngine.repositionTimes(turned, FusionTuning.standard)
        assertEquals(1, splits.size)
        assertTrue(abs(splits.first() - 100) < 2)
    }

    @Test
    fun codecRoundTripAndExport() {
        val run = demoRun.second
        val data = FusedRunCodec.encode(run)
        val back = assertNotNull(FusedRunCodec.decode(data))
        assertEquals(run.samples.size, back.samples.size)
        assertEquals(run.quality, back.quality)
        assertEquals(run.frame, back.frame)
        assertTrue(abs(back.startDate - run.startDate) < 1e-6)
        for ((a, b) in run.samples.zip(back.samples).take(500)) {
            assertTrue(abs(a.east - b.east) < 1e-2 && abs(a.t - b.t) < 1e-3)
            assertEquals(a.imuForceLateral == null, b.imuForceLateral == null)
        }
        // Version 1 (60 Byte je Messung, ohne IMU-Kraft) bleibt lesbar
        val jsonLength = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN).getInt(1)
        val head = 5 + jsonLength + 4
        val v1 = java.io.ByteArrayOutputStream()
        v1.write(1)
        v1.write(data, 1, head - 1)
        for (i in run.samples.indices) v1.write(data, head + i * FusedRunCodec.BYTES_PER_SAMPLE, 60)
        val old = assertNotNull(FusedRunCodec.decode(v1.toByteArray()))
        assertEquals(run.samples.size, old.samples.size)
        assertTrue(old.samples.all { it.imuForceLateral == null && it.imuForceUp == null })
        val csv = String(FusedRunCSVExporter.export(run, "Test"))
        assertEquals(run.samples.size + 1, csv.trim().split("\n").size)
        assertTrue(csv.startsWith("t,time,E,N,U,lat,lon"))
        val gpx = String(FusedRunGPXExporter.export(run, "A & B"))
        assertEquals(run.samples.size, gpx.split("<trkpt").size - 1)
        assertTrue(gpx.contains("A &amp; B"))
    }

    @Test
    fun storeKeepsFusedRunAndBackupCarriesIt() {
        val demo = loadDemo()
        val run = demoRun.second
        val root = kotlin.io.path.createTempDirectory("fused").toFile()
        val store = com.greg.skitracker.core.store.DayStore(root)
        var day = store.startDay(demo.start)
        day = store.finish(day, TrackingEngine(), emptyList(), demo.start + 200)
        val start = demo.start + 23
        val end = demo.start + 149
        store.storeFused(run.trimmed(start, end), start, end, day)
        assertNotNull(store.fusedRun(start, end, day))
        assertTrue(store.hasFusedRun(start, end, day))
        store.storeFused(run, start, end, day)
        assertEquals(1, store.fusedEntries(day).size)
        assertEquals(null, store.fusedRun(demo.start + 500, demo.start + 600, day))
        val text = store.exportBackup("test", demo.start + 300).encode()
        assertTrue(text.contains("\"fusedRuns\""))
        val store2 = com.greg.skitracker.core.store.DayStore(kotlin.io.path.createTempDirectory("fused2").toFile())
        assertEquals(1, store2.importBackup(com.greg.skitracker.core.backup.BackupFile.decode(text)))
        val day2 = store2.day(day.id)!!
        assertEquals(run.samples.size, store2.fusedRun(start, end, day2)?.samples?.size)
        root.deleteRecursively()
    }
}
