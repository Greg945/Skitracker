package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.analysis.TurnSegmentation
import com.greg.skitracker.core.analysis.TurnTuning
import com.greg.skitracker.core.geo.LocalFrame
import com.greg.skitracker.core.sensors.Quaternion
import com.greg.skitracker.core.sensors.Vector3
import com.greg.skitracker.core.tracking.VerticalEstimator
import com.greg.skitracker.core.tracking.VerticalTuning
import kotlin.math.IEEErem
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Fusion einer Abfahrt (wie `FusionEngine.swift`): Yaw-Suche, Vorwärtsfilter mit Knoten, RTS-Glättung rückwärts,
 * Ausgabe mit 25 Hz. Rein und deterministisch, läuft im Hintergrund.
 */
object FusionEngine {
    /** Fusioniert die Eingabe; teilt beim Umstecken des Handys und rechnet die Teile getrennt. */
    fun fuse(input: FusionInput, tuning: FusionTuning = FusionTuning.standard, turns: TurnTuning = TurnTuning.standard): FusedRun? {
        val clock = System.nanoTime()
        val splits = repositionTimes(input, tuning)
        val bounds = mergeShortPieces(
            (listOf(input.imu.firstOrNull()?.t ?: 0.0) + splits + listOf(input.imu.lastOrNull()?.t ?: 0.0)).sorted(),
            tuning.minSegmentDuration,
        )
        val samples = ArrayList<FusedRun.Sample>()
        var q = FusedRun.Quality(
            repositions = bounds.drop(1).dropLast(1), detectedRepositions = splits,
            attitudeSource = tuning.attitudeSource, baroUsable = input.baroUsableShare, gateEscapes = 0, groundUpdates = 0,
        )
        val gaps = ArrayList<Double>()
        var carry: PieceEnd? = null
        for (k in 0 until bounds.size - 1) {
            val res = fuseSegment(input, bounds[k], bounds[k + 1], tuning, carry)
            if (res == null) { carry = null; continue }
            val (part, end) = res
            carry = end
            samples.addAll(part.samples)
            val pq = part.quality
            q = q.copy(
                gateEscapes = (q.gateEscapes ?: 0) + (pq.gateEscapes ?: 0),
                groundUpdates = (q.groundUpdates ?: 0) + (pq.groundUpdates ?: 0),
                gpsAccepted = q.gpsAccepted + pq.gpsAccepted, gpsRejected = q.gpsRejected + pq.gpsRejected,
                velocityAccepted = q.velocityAccepted + pq.velocityAccepted,
                velocityRejected = q.velocityRejected + pq.velocityRejected,
                zuptUpdates = q.zuptUpdates + pq.zuptUpdates,
                initialYawDeg = if (samples.size == part.samples.size) pq.initialYawDeg else q.initialYawDeg,
                imuRate = pq.imuRate,
            )
            gaps += pq.yawScoreGap
        }
        if (samples.size <= 10) return null
        val gap = gaps.minOrNull() ?: 0.0
        val sig = samples.map { max(it.sigmaEast, it.sigmaNorth) }.sorted()
        q = q.copy(yawScoreGap = gap, attitudeUncertain = gap < tuning.yawUncertainGap, medianHorizontalSigma = sig[sig.size / 2])
        var run = FusedRun(input.startDate, input.frame, samples, q)
        run = run.copy(quality = run.quality.copy(bodyTurnRatio = TurnSegmentation.bodyTurnRatio(run, input.imu, turns)))
        return run.copy(quality = run.quality.copy(computeSeconds = (System.nanoTime() - clock) / 1e9))
    }

    /** Teilstücke unter [minimum] nicht weglassen, sondern dem kürzeren Nachbarn zuschlagen. */
    fun mergeShortPieces(bounds: List<Double>, minimum: Double): List<Double> {
        val b = bounds.toMutableList()
        while (b.size > 2) {
            val lengths = (0 until b.size - 1).map { b[it + 1] - b[it] }
            val i = lengths.indices.filter { lengths[it] < minimum }.minByOrNull { lengths[it] } ?: break
            when {
                i == 0 -> b.removeAt(1)
                i == lengths.size - 1 -> b.removeAt(i)
                else -> b.removeAt(if (lengths[i - 1] <= lengths[i + 1]) i else i + 1)
            }
        }
        return b
    }

    // Vorverarbeitung

    /** IMU-Inkremente je Intervall i (Messung i−1 → i), im Gerätesystem zum Zeitpunkt i−1. */
    class Increment(val dtheta: Vector3, val dv: Vector3, val dp: Vector3, val dt: Double)

    fun increments(imu: List<FusionInput.Imu>, source: FusionTuning.AttitudeSource): List<Increment> {
        if (imu.size <= 1) return emptyList()
        val out = ArrayList<Increment>(imu.size - 1)
        var prevR = SO3.matrix(imu[0].q)
        for (i in 1 until imu.size) {
            val a = imu[i - 1]
            val b = imu[i]
            val dt = b.t - a.t
            val r = SO3.matrix(b.q)
            val dR: Mat3
            val dtheta: Vector3
            if (source == FusionTuning.AttitudeSource.APPLE) {
                dR = prevR.transpose * r
                dtheta = SO3.log(dR)
            } else {
                dtheta = (a.w + b.w) * (0.5 * dt)
                dR = SO3.exp(dtheta)
            }
            prevR = r
            val dv = (a.f + dR * b.f) * (0.5 * dt)
            out += Increment(dtheta, dv, dv * (0.5 * dt), dt)
        }
        return out
    }

    /** Stillstand je IMU-Messung: kleine Streuung von |f| und kleine Drehrate über ein Fenster. */
    fun staticMask(imu: List<FusionInput.Imu>, tuning: FusionTuning): BooleanArray {
        val n = imu.size
        if (n <= 2) return BooleanArray(n)
        val rate = (n - 1) / max(imu[n - 1].t - imu[0].t, 1e-3)
        val half = max(1, (tuning.staticWindow * rate / 2).roundToInt())
        val sa = DoubleArray(n + 1)
        val sa2 = DoubleArray(n + 1)
        val sg = DoubleArray(n + 1)
        for (i in 0 until n) {
            val a = imu[i].f.length
            sa[i + 1] = sa[i] + a; sa2[i + 1] = sa2[i] + a * a; sg[i + 1] = sg[i] + imu[i].w.length
        }
        val mask = BooleanArray(n)
        for (i in 0 until n) {
            val lo = max(0, i - half)
            val hi = min(n, i + half + 1)
            val m = (hi - lo).toDouble()
            val mean = (sa[hi] - sa[lo]) / m
            val variance = max(0.0, (sa2[hi] - sa2[lo]) / m - mean * mean)
            mask[i] = sqrt(variance) < tuning.staticAccStd && (sg[hi] - sg[lo]) / m < tuning.staticGyroMax
        }
        val minLen = (tuning.staticMinDuration * rate).toInt()
        var i = 0
        while (i < n) {
            if (!mask[i]) { i++; continue }
            var j = i
            while (j < n && mask[j]) j++
            if (j - i < minLen) for (k in i until j) mask[k] = false
            i = j
        }
        return mask
    }

    /** ZUPT nur, wenn GPS nicht dagegen spricht (Sessellift: ruhig, aber in Fahrt). */
    fun zuptAllowed(input: FusionInput, staticMask: BooleanArray, tuning: FusionTuning): BooleanArray {
        val out = staticMask.copyOf()
        var k = 0
        val g = input.gnss
        for (i in input.imu.indices) {
            if (!out[i]) continue
            val t = input.imu[i].t
            while (k + 1 < g.size && abs(g[k + 1].t - t) <= abs(g[k].t - t)) k++
            if (g.isEmpty() || abs(g[k].t - t) >= 2) continue
            val s = g[k].speed
            if (s != null && s >= tuning.zuptMaxGpsSpeed) out[i] = false
        }
        return out
    }

    /** Zeitpunkte, an denen das Handy dauerhaft anders liegt. */
    fun repositionTimes(input: FusionInput, tuning: FusionTuning): List<Double> {
        val first = input.imu.firstOrNull() ?: return emptyList()
        val seconds = ArrayList<kotlin.Pair<Double, Vector3>>()
        var acc = Vector3.ZERO
        var count = 0
        var start = first.t
        val down = Vector3(0.0, 0.0, -1.0)
        for (s in input.imu) {
            acc += SO3.matrix(s.q).transpose * down
            count++
            if (s.t - start >= 1) {
                val m = acc * (1.0 / count)
                seconds += s.t to m * (1.0 / m.length)
                acc = Vector3.ZERO; count = 0; start = s.t
            }
        }
        var reference = seconds.firstOrNull()?.second ?: return emptyList()
        val limit = cos(tuning.repositionAngleDeg * PI / 180)
        var since: Double? = null
        val out = ArrayList<Double>()
        for ((t, g) in seconds) {
            if (g.dot(reference) < limit) {
                if (since == null) since = t
                val a = since
                if (t - a >= tuning.repositionDuration) {
                    out += a
                    reference = g
                    since = null
                }
            } else {
                since = null
            }
        }
        return out
    }

    // Ein Teilstück

    class Init(
        var i0: Int,
        /** Lage am Start (Gerät → Referenz) */
        var tilt: Mat3,
        var bg: Vector3,
        var p0: Vector3,
        var sigP0: Vector3,
        var bb0: Double,
        var v0: Vector3 = Vector3.ZERO,
        var covV0: Mat3 = Mat3(),
        /** true: Start im Stillstand (v = 0), false: Start in Fahrt */
        var standstill: Boolean = true,
        var sigBaroBias: Double? = null,
    )

    /** Geglätteter Endzustand eines Teilstücks: Startwerte für das nächste. */
    class PieceEnd(
        val t: Double, val p: Vector3, val v: Vector3, val bb: Double, val sigmaEast: Double, val sigmaNorth: Double,
    )

    internal class Dense(val t: Double, val p: Vector3, val v: Vector3, val r: Mat3, val node: Int, val bb: Double)

    class Run {
        var score = 0.0
        var quality = FusedRun.Quality()
        val nodeT = ArrayList<Double>()
        val nodePm = ArrayList<Matrix>()
        val nodePp = ArrayList<Matrix>()
        val nodePhi = ArrayList<Matrix>()
        val nodeD = ArrayList<DoubleArray>()
        internal val dense = ArrayList<Dense>()
        var endBaroBias: Double? = null
    }

    fun fuseSegment(input: FusionInput, from: Double, to: Double, tuning: FusionTuning, carry: PieceEnd? = null): kotlin.Pair<FusedRun, PieceEnd>? {
        val lo = input.imu.indexOfFirst { it.t >= from }.let { if (it < 0) 0 else it }
        val hi = input.imu.indexOfLast { it.t <= to }.let { if (it < 0) input.imu.size - 1 else it }
        if (hi - lo <= 50) return null
        val imu = input.imu.subList(lo, hi + 1).toList()
        val part = input.copy(
            imu = imu,
            gnss = input.gnss.filter { it.t >= from - 1 && it.t <= to + 1 },
            baro = input.baro.filter { it.t >= from - 1 && it.t <= to + 1 },
            ground = input.ground.filter { it.t >= from - 1 && it.t <= to + 1 },
        )
        if (part.gnss.size < 5) return null

        val inc = increments(imu, tuning.attitudeSource)
        val stat = staticMask(imu, tuning)
        val zupt = zuptAllowed(part, stat, tuning)
        val g = LocalFrame.normalGravity(input.frame.latitude, input.frame.altitude)
        val ini = initialize(part, zupt, tuning)
        if (carry != null) continuePiece(ini, carry, imu[ini.i0].t, tuning)
        var t = tuning
        // Ohne brauchbares Barometer im Teilstück wandert sein Versatz nicht
        if (part.baro.none { it.usable }) t = t.copy(baroBiasWalk = 0.0)

        // Yaw-Suche: mehrere Startrichtungen kurz durchrechnen, die mit der besten GPS-Übereinstimmung gewinnt
        val scores = ArrayList<kotlin.Pair<Double, Double>>()
        val firstMoving = part.gnss.firstOrNull { (it.speed ?: 0.0) > tuning.yawMotionSpeed && it.t > imu[ini.i0].t }
        if (firstMoving != null) {
            val stop = firstMoving.t + tuning.yawWindowAfterMotion
            for (k in 0 until tuning.yawHypotheses) {
                val yaw = 2 * PI * k / tuning.yawHypotheses
                val r = forward(part, inc, zupt, ini, yaw, g, t, store = false, stop = stop)
                scores += yaw to r.score
            }
        }
        scores.sortBy { it.second }
        val yaw0 = scores.firstOrNull()?.first ?: 0.0
        if (scores.isEmpty()) t = t.copy(initYawDeg = 180.0)
        val run = forward(part, inc, zupt, ini, yaw0, g, t, store = true, stop = null)
        if (run.nodeT.size <= 2 || run.dense.isEmpty()) return null
        var quality = run.quality
        val best = scores.firstOrNull()
        if (best != null) {
            val other = scores.drop(1).firstOrNull {
                abs((it.first - best.first).IEEErem(2 * PI)) > 1.1 * 2 * PI / max(tuning.yawHypotheses, 1)
            }
            if (other != null) quality = quality.copy(yawScoreGap = other.second - best.second)
        }
        quality = quality.copy(
            initialYawDeg = yaw0 * 180 / PI,
            imuRate = (imu.size - 1) / max(imu.last().t - imu.first().t, 1e-3),
        )

        val samples = addImuForces(smooth(run, tuning), imu)
        val last = samples.lastOrNull() ?: return null
        val end = PieceEnd(
            last.t, Vector3(last.east, last.north, last.up), Vector3(last.vEast, last.vNorth, last.vUp),
            run.endBaroBias ?: ini.bb0, last.sigmaEast, last.sigmaNorth,
        )
        return FusedRun(input.startDate, input.frame, samples, quality) to end
    }

    /** Teilstück nach dem Umstecken: Position, Geschwindigkeit und Barometer-Versatz aus dem Ende des vorigen. */
    fun continuePiece(ini: Init, end: PieceEnd, t0: Double, tuning: FusionTuning) {
        val dt = t0 - end.t
        if (abs(dt) >= 5) return
        ini.p0 = end.p + end.v * dt
        val grow = tuning.initSpeedChange * abs(dt)
        ini.sigP0 = Vector3(
            sqrt(end.sigmaEast * end.sigmaEast + grow * grow), sqrt(end.sigmaNorth * end.sigmaNorth + grow * grow),
            tuning.carrySigmaHeight,
        )
        ini.bb0 = end.bb
        ini.sigBaroBias = tuning.carrySigmaBaroBias
        if (!ini.standstill) {
            ini.v0 = end.v
            val sv = tuning.carrySigmaVelocity * tuning.carrySigmaVelocity
            ini.covV0 = Mat3.diagonal(sv, sv, sv)
        }
    }

    /** Starthöhe des ersten Teilstücks: Median der GPS-Höhen der ersten Sekunden (vAcc ≤ 8 m). */
    fun startHeight(gnss: List<FusionInput.Gnss>, t0: Double, tuning: FusionTuning): kotlin.Pair<Double, Double>? {
        val v = VerticalTuning.standard
        val near = gnss.filter { it.t >= t0 - 1 && it.t <= t0 + tuning.initHeightWindow && v.isReliable(it.verticalAccuracy) }
        if (near.size < 3) return null
        val sigma = near.sumOf { it.sigma.z } / near.size
        return VerticalEstimator.median(near.map { it.position.z }) to max(1.0, 1.25 * sigma / sqrt(near.size.toDouble()))
    }

    /** Startzustand im (von GPS bestätigten) Stillstand mit v = 0, sonst in Fahrt aus dem GPS. */
    fun initialize(input: FusionInput, zuptMask: BooleanArray, tuning: FusionTuning): Init {
        val imu = input.imu
        val rate = (imu.size - 1) / max(imu.last().t - imu.first().t, 1e-3)
        val start = imu[0].t
        var still: IntRange? = null
        var i = 0
        while (i < imu.size) {
            if (!zuptMask[i]) { i++; continue }
            var j = i
            while (j < imu.size && zuptMask[j]) j++
            if ((j - i).toDouble() >= rate) { still = i until j; break }
            i = j
        }
        var bg = Vector3.ZERO
        if (tuning.attitudeSource == FusionTuning.AttitudeSource.GYRO && still != null) {
            var s = Vector3.ZERO
            for (k in still) s += imu[k].w
            bg = s * (1.0 / (still.last - still.first + 1))
        }
        val gnss = input.gnss
        val h0 = { t: Double -> input.baro.firstOrNull { it.t >= t - 1 }?.height ?: input.baro.firstOrNull()?.height ?: 0.0 }

        if (still != null && imu[still.first].t - start <= tuning.initStandstillWithin) {
            val i0 = still.first
            val t0 = imu[i0].t
            val k = gnss.indexOfFirst { it.t >= t0 - 2 }.let { if (it < 0) 0 else it }
            var p0 = gnss[k].position
            var sig = if (abs(gnss[k].t - t0) < 5) gnss[k].sigma else Vector3(1e3, 1e3, 1e3)
            startHeight(gnss, t0, tuning)?.let { (up, s) -> p0 = Vector3(p0.x, p0.y, up); sig = Vector3(sig.x, sig.y, s) }
            val v = tuning.initVelocity * tuning.initVelocity
            return Init(i0, SO3.matrix(imu[i0].q), bg, p0, sig, p0.z - h0(t0), Vector3.ZERO, Mat3.diagonal(v, v, v), true)
        }

        // Start in Fahrt
        val t0 = start
        val vv = tuning.initVerticalVelocity * tuning.initVerticalVelocity
        var v0 = Vector3.ZERO
        val u = tuning.initVelocityUnknown * tuning.initVelocityUnknown
        var cov = Mat3.diagonal(u, u, u)
        val m = gnss.filter { it.hasVelocity }.minByOrNull { abs(it.t - t0) }
        if (m != null && abs(m.t - t0) <= tuning.initGpsMaxGap) {
            val grow = (tuning.initSpeedChange * abs(m.t - t0)).pow(2)
            v0 = Vector3(m.vEast, m.vNorth, 0.0)
            cov = Mat3(doubleArrayOf(m.covXX + grow, m.covXY, 0.0, m.covXY, m.covYY + grow, 0.0, 0.0, 0.0, vv))
        }
        val near = gnss.minBy { abs(it.t - t0) }
        val dt = t0 - near.t
        var p0 = near.position + Vector3(v0.x, v0.y, 0.0) * dt
        var sig = if (abs(dt) < 5) Vector3(
            sqrt(near.sigma.x * near.sigma.x + cov[0, 0] * dt * dt),
            sqrt(near.sigma.y * near.sigma.y + cov[1, 1] * dt * dt),
            sqrt(near.sigma.z * near.sigma.z + cov[2, 2] * dt * dt),
        ) else Vector3(1e3, 1e3, 1e3)
        startHeight(gnss, t0, tuning)?.let { (up, s) -> p0 = Vector3(p0.x, p0.y, up); sig = Vector3(sig.x, sig.y, s) }
        return Init(0, SO3.matrix(imu[0].q), bg, p0, sig, p0.z - h0(t0), v0, cov, false)
    }

    private sealed class Meas(val t: Double) {
        class G(val m: FusionInput.Gnss) : Meas(m.t)
        class B(val m: FusionInput.Baro) : Meas(m.t)
        class Gr(val m: FusionInput.Ground) : Meas(m.t)
    }

    /** Ein Durchlauf des Vorwärtsfilters, optional mit Knoten für die Glättung. */
    fun forward(
        input: FusionInput, inc: List<Increment>, zupt: BooleanArray, ini: Init, yaw: Double,
        gravity: Double, tuning: FusionTuning, store: Boolean, stop: Double?,
    ): Run {
        val imu = input.imu
        val f = Eskf(gravity, tuning)
        // Anfangslage: Neigung vom Lagesensor, Gier = Hypothese (dessen Referenz hat eine beliebige Nordrichtung)
        f.R = SO3.rotZ(yaw) * ini.tilt
        f.p = ini.p0
        f.v = ini.v0
        f.bg = ini.bg
        f.bb = ini.bb0
        val rp = tuning.initRollPitchDeg * PI / 180
        val yw = tuning.initYawDeg * PI / 180
        val attNav = Mat3.diagonal(rp * rp, rp * rp, yw * yw)
        val attBody = f.R.transpose * attNav * f.R
        val p = Matrix(Eskf.N, Eskf.N)
        val sp = doubleArrayOf(ini.sigP0.x, ini.sigP0.y, ini.sigP0.z)
        val gb = if (tuning.attitudeSource == FusionTuning.AttitudeSource.APPLE) tuning.initGyroBiasApple else tuning.initGyroBiasGyro
        for (i in 0 until 3) {
            p[i, i] = sp[i] * sp[i]
            p[9 + i, 9 + i] = tuning.initAccBias * tuning.initAccBias
            p[12 + i, 12 + i] = gb * gb
        }
        Eskf.set(p, 3, 3, ini.covV0)
        Eskf.set(p, 6, 6, attBody)
        val sb = ini.sigBaroBias ?: tuning.initBaroBias
        p[15, 15] = sb * sb
        f.P = p

        val out = Run()
        var rejP = 0
        var rejV = 0
        var rejB = 0
        var phi = Matrix.identity(Eskf.N)
        var gateEscapes = 0
        var groundUpdates = 0
        var gpsAccepted = 0
        var gpsRejected = 0
        var velAccepted = 0
        var velRejected = 0
        var zuptUpdates = 0

        fun addNode(t: Double, pm: Matrix, d: DoubleArray) {
            out.nodeT += t; out.nodePm += pm; out.nodePp += f.P; out.nodePhi += phi; out.nodeD += d
            phi = Matrix.identity(Eskf.N)
        }
        fun addDense(t: Double) {
            out.dense += Dense(t, f.p, f.v, f.R, out.nodeT.size - 1, f.bb)
        }
        fun add(d: DoubleArray, dx: DoubleArray) { for (i in 0 until Eskf.N) d[i] += dx[i] }

        fun gnssUpdate(m: FusionInput.Gnss): DoubleArray {
            val d = DoubleArray(Eskf.N)
            val s = m.sigma * tuning.gpsPositionScale
            val y = doubleArrayOf(m.position.x - f.p.x, m.position.y - f.p.y, m.position.z - f.p.z)
            if (rejP >= tuning.maxConsecutiveRejects) {
                gateEscapes++
                // Notausgang: GPS liegt dauerhaft woanders. Positionsunsicherheit auf die Abweichung aufblähen.
                f.P = f.P.copy()   // gespeicherte Knoten teilen sich sonst die Matrix
                for (k in 0 until 3) f.P[k, k] = f.P[k, k] + y[k] * y[k]
            }
            val r = f.update(y, Eskf.hPosition, Matrix.diagonal(s.x * s.x, s.y * s.y, s.z * s.z), rejP < tuning.maxConsecutiveRejects)
            out.score += min(r.nis, Eskf.CHI2[3]!!) + r.logDetS
            if (r.dx != null) { rejP = 0; gpsAccepted++; add(d, r.dx) } else { rejP++; gpsRejected++ }
            if (tuning.gpsUseVelocity && m.hasVelocity) {
                val yv = doubleArrayOf(m.vEast - f.v.x, m.vNorth - f.v.y)
                if (rejV >= tuning.maxConsecutiveRejects) {
                    gateEscapes++
                    f.P = f.P.copy()
                    for (k in 0 until 2) f.P[3 + k, 3 + k] = f.P[3 + k, 3 + k] + yv[k] * yv[k]
                }
                val rv = f.update(
                    yv, Eskf.hVelocity2D, Matrix(2, 2, doubleArrayOf(m.covXX, m.covXY, m.covXY, m.covYY)),
                    rejV < tuning.maxConsecutiveRejects,
                )
                out.score += min(rv.nis, Eskf.CHI2[2]!!) + rv.logDetS
                if (rv.dx != null) { rejV = 0; velAccepted++; add(d, rv.dx) } else { rejV++; velRejected++ }
            }
            return d
        }

        fun baroUpdate(b: FusionInput.Baro): DoubleArray {
            val y = doubleArrayOf(b.height - (f.p.z - f.bb))
            val r = f.update(y, Eskf.hBaro, Matrix.diagonal(tuning.baroSigma * tuning.baroSigma), rejB < tuning.maxConsecutiveRejects)
            if (r.dx != null) { rejB = 0; return r.dx }
            rejB++
            return DoubleArray(Eskf.N)
        }

        fun groundUpdate(m: FusionInput.Ground): DoubleArray {
            val r = f.update(doubleArrayOf(m.up - f.p.z), Eskf.hHeight, Matrix.diagonal(m.sigma * m.sigma), true)
            val dx = r.dx ?: return DoubleArray(Eskf.N)
            groundUpdates++
            return dx
        }

        // Ereignisse (GPS, Barometer nur wo es zum GPS passt, Gelände) nach Zeit
        val meas = (input.gnss.map { Meas.G(it) } + input.baro.filter { it.usable }.map { Meas.B(it) } +
            input.ground.map { Meas.Gr(it) }).sortedBy { it.t }
        val t0 = imu[ini.i0].t
        var mi = meas.indexOfFirst { it.t > t0 }.let { if (it < 0) meas.size else it }
        if (store) { addNode(t0, f.P, DoubleArray(Eskf.N)); addDense(t0) }
        var nextNode = t0 + 1 / tuning.nodeRate
        var nextDense = t0 + 1 / tuning.outputRate
        var lastZupt = Double.NEGATIVE_INFINITY
        val zuptDt = 1 / tuning.zuptRate
        val zaruNoise = tuning.zaruSigma * tuning.zaruSigma

        // Summen der Drehinkremente für ZARU über ein Fenster
        val cumTheta = ArrayList<Vector3>(inc.size + 1).also { it += Vector3.ZERO }
        val cumT = DoubleArray(inc.size + 1)
        for ((k, s) in inc.withIndex()) { cumTheta += cumTheta[k] + s.dtheta; cumT[k + 1] = cumT[k] + s.dt }
        val zaruSpan = max(1, (tuning.staticWindow * (imu.size - 1) / max(imu.last().t - imu.first().t, 1e-3)).roundToInt())
        val zs = tuning.zuptSigma * tuning.zuptSigma

        var i = ini.i0 + 1
        while (i < imu.size) {
            val ta = imu[i - 1].t
            val tb = imu[i].t
            if (stop != null && ta > stop) break
            val step = inc[i - 1]
            val dt = step.dt
            var tcur = ta
            while (mi < meas.size && meas[mi].t <= tb) {
                val tm = meas[mi].t
                if (tm > tcur) {
                    val a = (tm - tcur) / dt
                    phi = f.predict(step.dtheta * a, step.dv * a, step.dp * (a * a), tm - tcur) * phi
                    tcur = tm
                }
                val pm = f.P
                val d = when (val e = meas[mi]) {
                    is Meas.G -> gnssUpdate(e.m)
                    is Meas.B -> baroUpdate(e.m)
                    is Meas.Gr -> groundUpdate(e.m)
                }
                if (store) { addNode(tm, pm, d); addDense(tm) }
                mi++
            }
            if (tb > tcur) {
                val a = (tb - tcur) / dt
                phi = f.predict(step.dtheta * a, step.dv * a, step.dp * (a * a), tb - tcur) * phi
            }
            val pm = f.P
            val d = DoubleArray(Eskf.N)
            var node = false
            if (zupt[i] && tb - lastZupt >= zuptDt) {
                val rz = f.update(doubleArrayOf(-f.v.x, -f.v.y, -f.v.z), Eskf.hVelocity3D, Matrix.diagonal(zs, zs, zs), false)
                rz.dx?.let { add(d, it) }
                // ZARU: gemessene Drehung (über das Stillstandsfenster gemittelt) ≈ Bias
                val j = max(0, i - zaruSpan)
                val span = cumT[i] - cumT[j]
                val w = if (span > 0) (cumTheta[i] - cumTheta[j]) * (1 / span) else Vector3.ZERO
                val wn = zaruNoise + tuning.gyroNoise * tuning.gyroNoise / max(span, 1e-3)
                val rw = f.update(doubleArrayOf(w.x - f.bg.x, w.y - f.bg.y, w.z - f.bg.z), Eskf.hGyroBias, Matrix.diagonal(wn, wn, wn), false)
                rw.dx?.let { add(d, it) }
                lastZupt = tb
                zuptUpdates++
                node = true
            }
            if (tb >= nextNode) {
                node = true
                nextNode += 1 / tuning.nodeRate
            }
            if (store) {
                if (node) addNode(tb, pm, d)
                if (tb >= nextDense) {
                    addDense(tb)
                    nextDense += 1 / tuning.outputRate
                }
            }
            if ((i - ini.i0) % 2000 == 0) f.R = SO3.orthonormalize(f.R)
            i++
        }
        out.quality = out.quality.copy(
            gpsAccepted = gpsAccepted, gpsRejected = gpsRejected, velocityAccepted = velAccepted,
            velocityRejected = velRejected, zuptUpdates = zuptUpdates, gateEscapes = gateEscapes, groundUpdates = groundUpdates,
        )
        return out
    }

    /** Spezifische Kraft der IMU je Ausgabeschritt, mit der geglätteten Lage nach ENU gedreht. */
    fun addImuForces(samples: List<FusedRun.Sample>, imu: List<FusionInput.Imu>): List<FusedRun.Sample> {
        if (samples.size <= 1) return samples
        val out = ArrayList<FusedRun.Sample>(samples.size)
        var j = 0
        for (i in samples.indices) {
            val s = samples[i]
            val lo = if (i > 0) (samples[i - 1].t + s.t) / 2 else s.t - 0.02
            val hi = if (i + 1 < samples.size) (s.t + samples[i + 1].t) / 2 else s.t + 0.02
            while (j < imu.size && imu[j].t < lo) j++
            var f = Vector3.ZERO
            var count = 0
            var m = j
            while (m < imu.size && imu[m].t < hi) { f += imu[m].f; count++; m++ }
            val speed = s.horizontalSpeed
            if (count == 0 || speed < 0.5) { out += s; continue }
            val fn = SO3.matrix(s.attitude) * (f * (1.0 / count))
            out += s.copy(imuForceLateral = (-s.vNorth * fn.x + s.vEast * fn.y) / speed, imuForceUp = fn.z)
        }
        return out
    }

    // Glättung (RTS über die Knoten)

    fun smooth(run: Run, tuning: FusionTuning): List<FusedRun.Sample> {
        val n = run.nodeT.size
        val e = Array(n) { DoubleArray(Eskf.N) }
        val psDiag = Array(n) { DoubleArray(Eskf.N) }
        var ps = run.nodePp[n - 1]
        psDiag[n - 1] = ps.diagonalValues
        for (k in n - 2 downTo 0) {
            val pm1 = run.nodePm[k + 1]
            val phi1 = run.nodePhi[k + 1]
            val ppk = run.nodePp[k]
            // C = Ppk Φᵀ Pm1⁻¹ = (Pm1⁻¹ Φ Ppk)ᵀ
            val x = Matrix.solveSPD(pm1, phi1 * ppk)
            if (x == null) {
                e[k] = e[k + 1]; psDiag[k] = ppk.diagonalValues; ps = ppk; continue
            }
            val c = x.transposed
            val next = e[k + 1].copyOf()
            for (i in 0 until Eskf.N) next[i] += run.nodeD[k + 1][i]
            e[k] = c.times(next)
            ps = (ppk + c * (ps - pm1) * c.transposed).symmetrized
            psDiag[k] = ps.diagonalValues
        }

        val out = ArrayList<FusedRun.Sample>(run.dense.size)
        for (d in run.dense) {
            val k = max(d.node, 0)
            val corr = e[k].copyOf()
            val pd = psDiag[k].copyOf()
            if (k + 1 < n) {
                val span = run.nodeT[k + 1] - run.nodeT[k]
                val a = if (span > 1e-9) min(max((d.t - run.nodeT[k]) / span, 0.0), 1.0) else 0.0
                for (i in 0 until Eskf.N) {
                    corr[i] = (1 - a) * e[k][i] + a * (e[k + 1][i] + run.nodeD[k + 1][i])
                    pd[i] = (1 - a) * psDiag[k][i] + a * psDiag[k + 1][i]
                }
            }
            val p = d.p + Vector3(corr[0], corr[1], corr[2])
            val v = d.v + Vector3(corr[3], corr[4], corr[5])
            val r = d.r * SO3.exp(Vector3(corr[6], corr[7], corr[8]))
            run.endBaroBias = d.bb + corr[15]
            out += FusedRun.Sample(
                d.t, p.x, p.y, p.z, v.x, v.y, v.z, SO3.quaternion(r),
                sqrt(max(pd[0], 0.0)), sqrt(max(pd[1], 0.0)), sqrt(max(pd[2], 0.0)), 0.0,
            )
        }
        // Dichte Einträge zur selben Zeit (Messung und IMU-Schritt) zusammenlegen
        val distinct = ArrayList<FusedRun.Sample>(out.size)
        for (s in out) if (distinct.isEmpty() || s.t - distinct.last().t > 1e-6) distinct += s
        val unique = resample(distinct, tuning.outputRate)
        // Körpertempo: Vektor über 2 s mitteln, dann Betrag
        val half = tuning.bodySpeedWindow / 2
        var lo = 0
        var hi = 0
        var se = 0.0
        var sn = 0.0
        for (i in unique.indices) {
            val t = unique[i].t
            while (hi < unique.size && unique[hi].t <= t + half) { se += unique[hi].vEast; sn += unique[hi].vNorth; hi++ }
            while (unique[lo].t < t - half) { se -= unique[lo].vEast; sn -= unique[lo].vNorth; lo++ }
            val c = (hi - lo).toDouble()
            unique[i] = unique[i].copy(bodySpeed = sqrt((se / c) * (se / c) + (sn / c) * (sn / c)))
        }
        return unique
    }

    /**
     * Gleichmäßiges Raster mit [rate] Hz ab dem ersten Punkt (wie `FusionEngine.resample` auf iOS). Die dichten Punkte
     * liegen auf IMU-Messungen und GPS-/Barometer-Zeiten (0–50 ms auseinander, je nach Rundung der Zeitstempel); die
     * Schwunganalyse rechnet aber mit festem Schritt. Ort kubisch (Hermite mit den Geschwindigkeiten), Rest linear,
     * Lage per nlerp.
     */
    fun resample(s: List<FusedRun.Sample>, rate: Double): MutableList<FusedRun.Sample> {
        if (s.size <= 1 || rate <= 0) return s.toMutableList()
        val first = s.first()
        val count = floor((s.last().t - first.t) * rate + 1e-6).toInt() + 1
        val out = ArrayList<FusedRun.Sample>(count)
        var j = 0
        for (k in 0 until count) {
            val t = first.t + k / rate
            while (j + 2 < s.size && s[j + 1].t <= t) j++
            val a = s[j]
            val b = s[j + 1]
            val h = b.t - a.t
            val x = min(max((t - a.t) / h, 0.0), 1.0)
            fun lin(u: Double, v: Double) = u + (v - u) * x
            fun hermite(p0: Double, v0: Double, p1: Double, v1: Double): Double {
                val x2 = x * x
                val x3 = x2 * x
                return (2 * x3 - 3 * x2 + 1) * p0 + (x3 - 2 * x2 + x) * h * v0 +
                    (3 * x2 - 2 * x3) * p1 + (x3 - x2) * h * v1
            }
            val qa = a.attitude
            val qb = b.attitude
            // q und −q sind dieselbe Lage: kürzeren Weg nehmen
            val sign = if (qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w < 0) -1.0 else 1.0
            val q = Quaternion(lin(qa.x, sign * qb.x), lin(qa.y, sign * qb.y), lin(qa.z, sign * qb.z), lin(qa.w, sign * qb.w)).normalized
            out += FusedRun.Sample(
                t, hermite(a.east, a.vEast, b.east, b.vEast), hermite(a.north, a.vNorth, b.north, b.vNorth),
                hermite(a.up, a.vUp, b.up, b.vUp),
                lin(a.vEast, b.vEast), lin(a.vNorth, b.vNorth), lin(a.vUp, b.vUp), q,
                lin(a.sigmaEast, b.sigmaEast), lin(a.sigmaNorth, b.sigmaNorth), lin(a.sigmaUp, b.sigmaUp), 0.0,
            )
        }
        return out
    }
}
