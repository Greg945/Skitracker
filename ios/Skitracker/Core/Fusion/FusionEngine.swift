import Foundation
import simd

/// Fusion einer Abfahrt (FUSION_PLAN 5): Yaw-Suche, Vorwärtsfilter mit Knoten, RTS-Glättung rückwärts,
/// Ausgabe mit 25 Hz. Rein und deterministisch, läuft abseits des Main Actors (`FusionService`).
nonisolated enum FusionEngine {
    typealias V = SIMD3<Double>

    /// Fusioniert die Eingabe; teilt beim Umstecken des iPhones und rechnet die Teile getrennt.
    static func fuse(_ input: FusionInput, tuning: FusionTuning = .standard, turns: TurnTuning = .standard) -> FusedRun? {
        let clock = Date()
        let splits = repositionTimes(input, tuning: tuning)
        var bounds = [input.imu.first?.t ?? 0] + splits + [input.imu.last?.t ?? 0]
        bounds = mergeShortPieces(bounds.sorted(), minimum: tuning.minSegmentDuration)
        var samples: [FusedRun.Sample] = []
        var quality = FusedRun.Quality()
        // Anzeige „Umgesteckt“: nur die Grenzen, an denen wirklich getrennt gerechnet wird (KORREKTUR2 3)
        quality.repositions = Array(bounds.dropFirst().dropLast())
        quality.detectedRepositions = splits
        quality.attitudeSource = tuning.attitudeSource
        quality.baroUsable = input.baroUsableShare
        quality.gateEscapes = 0
        quality.groundUpdates = 0
        var gaps: [Double] = []
        var carry: PieceEnd?
        for (a, b) in zip(bounds, bounds.dropFirst()) {
            guard let (part, end) = fuseSegment(input, from: a, to: b, tuning: tuning, carry: carry) else {
                carry = nil
                continue
            }
            carry = end
            samples.append(contentsOf: part.samples)
            quality.gateEscapes = (quality.gateEscapes ?? 0) + (part.quality.gateEscapes ?? 0)
            quality.groundUpdates = (quality.groundUpdates ?? 0) + (part.quality.groundUpdates ?? 0)
            quality.gpsAccepted += part.quality.gpsAccepted
            quality.gpsRejected += part.quality.gpsRejected
            quality.velocityAccepted += part.quality.velocityAccepted
            quality.velocityRejected += part.quality.velocityRejected
            quality.zuptUpdates += part.quality.zuptUpdates
            if samples.count == part.samples.count { quality.initialYawDeg = part.quality.initialYawDeg }
            gaps.append(part.quality.yawScoreGap)
            quality.imuRate = part.quality.imuRate
        }
        guard samples.count > 10 else { return nil }
        quality.yawScoreGap = gaps.min() ?? 0
        quality.attitudeUncertain = quality.yawScoreGap < tuning.yawUncertainGap
        let sig = samples.map { max($0.sigmaEast, $0.sigmaNorth) }.sorted()
        quality.medianHorizontalSigma = sig[sig.count / 2]
        var run = FusedRun(startDate: input.startDate, frame: input.frame, samples: samples, quality: quality)
        run.quality.bodyTurnRatio = TurnSegmentation.bodyTurnRatio(run, imu: input.imu, tuning: turns)
        run.quality.computeSeconds = Date().timeIntervalSince(clock)
        return run
    }

    /// Teilstücke unter `minimum` (z. B. kurz in der Hand, dann in die Tasche) nicht weglassen, sondern
    /// dem Nachbarn zuschlagen: dem kürzeren, damit die langen Teile ihre eigene Yaw-Suche behalten.
    /// Sonst fehlt dort die Bahn (Spaziergang 20.12.2026: die ersten 19 s und 27 s in der Mitte).
    static func mergeShortPieces(_ bounds: [Double], minimum: Double) -> [Double] {
        var b = bounds
        while b.count > 2 {
            let lengths = zip(b, b.dropFirst()).map { $1 - $0 }
            guard let i = lengths.indices.filter({ lengths[$0] < minimum }).min(by: { lengths[$0] < lengths[$1] }) else { break }
            if i == 0 { b.remove(at: 1) }
            else if i == lengths.count - 1 { b.remove(at: i) }
            else { b.remove(at: lengths[i - 1] <= lengths[i + 1] ? i : i + 1) }
        }
        return b
    }

    // MARK: Vorverarbeitung

    /// IMU-Inkremente je Intervall i (Messung i−1 → i), im Gerätesystem zum Zeitpunkt i−1.
    struct Increment {
        var dtheta: V, dv: V, dp: V, dt: Double
    }

    static func increments(_ imu: [FusionInput.Imu], source: FusionTuning.AttitudeSource) -> [Increment] {
        guard imu.count > 1 else { return [] }
        var out: [Increment] = []
        out.reserveCapacity(imu.count - 1)
        var prevR = SO3.matrix(imu[0].q)
        for i in 1..<imu.count {
            let a = imu[i - 1], b = imu[i]
            let dt = b.t - a.t
            let R = SO3.matrix(b.q)
            let dR: simd_double3x3
            let dtheta: V
            switch source {
            case .apple:
                dR = prevR.transpose * R
                dtheta = SO3.log(dR)
            case .gyro:
                dtheta = (a.w + b.w) * 0.5 * dt
                dR = SO3.exp(dtheta)
            }
            prevR = R
            let dv = 0.5 * (a.f + dR * b.f) * dt
            out.append(Increment(dtheta: dtheta, dv: dv, dp: 0.5 * dv * dt, dt: dt))
        }
        return out
    }

    /// Stillstand je IMU-Messung: kleine Streuung von |f| und kleine Drehrate über ein Fenster.
    static func staticMask(_ imu: [FusionInput.Imu], tuning: FusionTuning) -> [Bool] {
        let n = imu.count
        guard n > 2 else { return [Bool](repeating: false, count: n) }
        let rate = Double(n - 1) / max(imu[n - 1].t - imu[0].t, 1e-3)
        let half = max(1, Int((tuning.staticWindow * rate / 2).rounded()))
        let a = imu.map { simd_length($0.f) }
        let g = imu.map { simd_length($0.w) }
        // gleitende Summen
        var sa = [0.0], sa2 = [0.0], sg = [0.0]
        for i in 0..<n { sa.append(sa[i] + a[i]); sa2.append(sa2[i] + a[i] * a[i]); sg.append(sg[i] + g[i]) }
        var mask = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let lo = max(0, i - half), hi = min(n, i + half + 1)
            let m = Double(hi - lo)
            let mean = (sa[hi] - sa[lo]) / m
            let variance = max(0, (sa2[hi] - sa2[lo]) / m - mean * mean)
            mask[i] = variance.squareRoot() < tuning.staticAccStd && (sg[hi] - sg[lo]) / m < tuning.staticGyroMax
        }
        // zu kurze Stillstände verwerfen
        let minLen = Int(tuning.staticMinDuration * rate)
        var i = 0
        while i < n {
            guard mask[i] else { i += 1; continue }
            var j = i
            while j < n, mask[j] { j += 1 }
            if j - i < minLen { for k in i..<j { mask[k] = false } }
            i = j
        }
        return mask
    }

    /// ZUPT nur, wenn GPS nicht dagegen spricht (Sessellift: ruhig, aber in Fahrt).
    static func zuptAllowed(_ input: FusionInput, staticMask: [Bool], tuning: FusionTuning) -> [Bool] {
        var out = staticMask
        var k = 0
        let g = input.gnss
        for i in input.imu.indices where out[i] {
            let t = input.imu[i].t
            while k + 1 < g.count, abs(g[k + 1].t - t) <= abs(g[k].t - t) { k += 1 }
            guard !g.isEmpty, abs(g[k].t - t) < 2 else { continue }
            if let s = g[k].speed, s >= tuning.zuptMaxGpsSpeed { out[i] = false }
        }
        return out
    }

    /// Zeitpunkte, an denen das iPhone dauerhaft anders liegt (Schwerkraftrichtung im Gerät dreht
    /// sich um mehr als `repositionAngleDeg` für mindestens `repositionDuration`).
    static func repositionTimes(_ input: FusionInput, tuning: FusionTuning) -> [Double] {
        guard let first = input.imu.first else { return [] }
        // Schwerkraftrichtung im Gerät je Sekunde (aus Apples Lage, unabhängig von der Beschleunigung)
        var seconds: [(t: Double, g: V)] = []
        var acc = V.zero, count = 0, start = first.t
        for s in input.imu {
            let R = SO3.matrix(s.q)
            acc += R.transpose * V(0, 0, -1)
            count += 1
            if s.t - start >= 1 {
                seconds.append((s.t, simd_normalize(acc / Double(count))))
                acc = .zero; count = 0; start = s.t
            }
        }
        guard var reference = seconds.first?.g else { return [] }
        let limit = cos(tuning.repositionAngleDeg * .pi / 180)
        var since: Double?
        var out: [Double] = []
        for s in seconds {
            if simd_dot(s.g, reference) < limit {
                if since == nil { since = s.t }
                if let a = since, s.t - a >= tuning.repositionDuration {
                    out.append(a)
                    reference = s.g
                    since = nil
                }
            } else {
                since = nil
            }
        }
        return out
    }

    // MARK: Ein Teilstück

    struct Init {
        var i0: Int
        var tilt: simd_double3x3   // Apples Lage am Start (Gerät → Referenz)
        var bg: V
        var p0: V
        var sigP0: V
        var bb0: Double
        /// Startgeschwindigkeit (ENU) und ihre Kovarianz: 0 im Stillstand, sonst aus dem GPS
        var v0 = V.zero
        var covV0 = simd_double3x3(diagonal: V(repeating: 0))
        /// true: Start im Stillstand (v = 0), false: Start in Fahrt
        var standstill = true
        /// Unsicherheit des Barometer-Versatzes am Start, m (nil = `tuning.initBaroBias`)
        var sigBaroBias: Double?
    }

    /// Geglätteter Endzustand eines Teilstücks: Startwerte für das nächste (KORREKTUR2 2.2).
    struct PieceEnd {
        var t: Double
        var p: V
        var v: V
        var bb: Double
        /// horizontale 1σ der Position am Ende, m
        var sigmaEast: Double, sigmaNorth: Double
    }

    final class Run {
        var score = 0.0
        var quality = FusedRun.Quality()
        // Knoten für die Glättung
        var nodeT: [Double] = []
        var nodePm: [Matrix] = []
        var nodePp: [Matrix] = []
        var nodePhi: [Matrix] = []
        var nodeD: [[Double]] = []
        // dichte Bahn (mit Ausgaberate)
        var dense: [(t: Double, p: V, v: V, R: simd_double3x3, node: Int, sig: V, bb: Double)] = []
        /// geglätteter Barometer-Versatz am Ende (aus `smooth`)
        var endBaroBias: Double?
    }

    static func fuseSegment(_ input: FusionInput, from: Double, to: Double, tuning: FusionTuning,
                            carry: PieceEnd? = nil) -> (FusedRun, PieceEnd)? {
        let lo = input.imu.firstIndex { $0.t >= from } ?? 0
        let hi = (input.imu.lastIndex { $0.t <= to } ?? input.imu.count - 1)
        guard hi - lo > 50 else { return nil }
        let imu = Array(input.imu[lo...hi])
        var part = input
        part.imu = imu
        part.gnss = input.gnss.filter { $0.t >= from - 1 && $0.t <= to + 1 }
        part.baro = input.baro.filter { $0.t >= from - 1 && $0.t <= to + 1 }
        part.ground = input.ground.filter { $0.t >= from - 1 && $0.t <= to + 1 }
        guard part.gnss.count >= 5 else { return nil }

        let inc = increments(imu, source: tuning.attitudeSource)
        let stat = staticMask(imu, tuning: tuning)
        let zupt = zuptAllowed(part, staticMask: stat, tuning: tuning)
        let g = LocalFrame.normalGravity(latitude: input.frame.latitude, altitude: input.frame.altitude)
        var ini = initialize(part, zuptMask: zupt, tuning: tuning)
        if let carry { continuePiece(&ini, from: carry, start: imu[ini.i0].t, tuning: tuning) }
        var t = tuning
        // Ohne brauchbares Barometer im Teilstück wandert sein Versatz nicht (KORREKTUR2 2.3)
        if !part.baro.contains(where: \.usable) { t.baroBiasWalk = 0 }

        // Yaw-Suche: mehrere Startrichtungen kurz durchrechnen, die mit der besten GPS-Übereinstimmung gewinnt
        var scores: [(yaw: Double, score: Double)] = []
        if let firstMoving = part.gnss.first(where: { ($0.speed ?? 0) > tuning.yawMotionSpeed && $0.t > imu[ini.i0].t }) {
            let stop = firstMoving.t + tuning.yawWindowAfterMotion
            for k in 0..<tuning.yawHypotheses {
                let yaw = 2 * Double.pi * Double(k) / Double(tuning.yawHypotheses)
                let r = forward(part, inc: inc, zupt: zupt, ini: ini, yaw: yaw, gravity: g, tuning: t, store: false, stop: stop)
                scores.append((yaw, r.score))
            }
        }
        scores.sort { $0.score < $1.score }
        let yaw0 = scores.first?.yaw ?? 0
        if scores.isEmpty { t.initYawDeg = 180 }
        let run = forward(part, inc: inc, zupt: zupt, ini: ini, yaw: yaw0, gravity: g, tuning: t, store: true, stop: nil)
        guard run.nodeT.count > 2, !run.dense.isEmpty else { return nil }
        var quality = run.quality
        // Abstand zur besten deutlich anderen Richtung (Nachbarn ±30° laufen meist zur selben Lösung)
        if let best = scores.first,
           let other = scores.dropFirst().first(where: { abs(remainder($0.yaw - best.yaw, 2 * .pi)) > 1.1 * 2 * .pi / Double(max(tuning.yawHypotheses, 1)) }) {
            quality.yawScoreGap = other.score - best.score
        }
        quality.initialYawDeg = yaw0 * 180 / .pi
        quality.imuRate = Double(imu.count - 1) / max(imu.last!.t - imu.first!.t, 1e-3)

        var samples = smooth(run, tuning: tuning)
        addImuForces(&samples, imu: imu)
        guard let last = samples.last else { return nil }
        let end = PieceEnd(t: last.t, p: V(last.east, last.north, last.up), v: V(last.vEast, last.vNorth, last.vUp),
                           bb: run.endBaroBias ?? ini.bb0, sigmaEast: last.sigmaEast, sigmaNorth: last.sigmaNorth)
        return (FusedRun(startDate: input.startDate, frame: input.frame, samples: samples, quality: quality), end)
    }

    /// Teilstück nach dem Umstecken: Position (vor allem Höhe), Geschwindigkeit und Barometer-Versatz aus dem
    /// geglätteten Ende des vorigen statt aus einem einzelnen GPS-Fix; sonst entsteht eine Höhentreppe.
    /// Die Yaw-Suche bleibt (die Lage im Gerät hat sich geändert, die Bahn nicht).
    static func continuePiece(_ ini: inout Init, from end: PieceEnd, start t0: Double, tuning: FusionTuning) {
        let dt = t0 - end.t
        guard abs(dt) < 5 else { return }
        ini.p0 = end.p + end.v * dt
        let grow = tuning.initSpeedChange * abs(dt)
        ini.sigP0 = V((end.sigmaEast * end.sigmaEast + grow * grow).squareRoot(),
                      (end.sigmaNorth * end.sigmaNorth + grow * grow).squareRoot(),
                      tuning.carrySigmaHeight)
        ini.bb0 = end.bb
        ini.sigBaroBias = tuning.carrySigmaBaroBias
        if !ini.standstill {
            ini.v0 = end.v
            let sv = tuning.carrySigmaVelocity * tuning.carrySigmaVelocity
            ini.covV0 = simd_double3x3(diagonal: V(sv, sv, sv))
        }
    }

    /// Starthöhe des ersten Teilstücks: Median der GPS-Höhen der ersten Sekunden (vAcc ≤ 8 m) statt eines Fixes.
    static func startHeight(_ gnss: [FusionInput.Gnss], at t0: Double, tuning: FusionTuning) -> (up: Double, sigma: Double)? {
        let v = VerticalTuning.standard
        let near = gnss.filter { $0.t >= t0 - 1 && $0.t <= t0 + tuning.initHeightWindow
            && v.isReliable(verticalAccuracy: $0.verticalAccuracy) }
        guard near.count >= 3 else { return nil }
        let sigma = near.map(\.sigma.z).reduce(0, +) / Double(near.count)
        return (VerticalEstimator.median(near.map(\.position.z)), max(1, 1.25 * sigma / Double(near.count).squareRoot()))
    }

    /// Startzustand. Im Stillstand (nur einer, den auch GPS bestätigt: `zuptAllowed`, ab
    /// `initStandstillWithin` s nach dem Anfang) mit v = 0; sonst beginnen die Daten in Fahrt (Sessellift,
    /// Bewegungssensoren erst beim Losfahren gestartet, Teilstück nach dem Umstecken): Geschwindigkeit aus
    /// dem zeitlich nächsten GPS-Fix mit Tempo, Position aus dem nächsten Fix, auf den Start fortgeschrieben.
    static func initialize(_ input: FusionInput, zuptMask: [Bool], tuning: FusionTuning) -> Init {
        let imu = input.imu
        let rate = Double(imu.count - 1) / max(imu.last!.t - imu.first!.t, 1e-3)
        let start = imu[0].t
        // erster bestätigter Stillstand von mindestens 1 s
        var still: Range<Int>?
        var i = 0
        while i < imu.count {
            guard zuptMask[i] else { i += 1; continue }
            var j = i
            while j < imu.count, zuptMask[j] { j += 1 }
            if Double(j - i) >= rate { still = i..<j; break }
            i = j
        }
        var bg = V.zero
        if tuning.attitudeSource == .gyro, let r = still {
            bg = imu[r].reduce(V.zero) { $0 + $1.w } / Double(r.count)
        }
        let gnss = input.gnss
        let h0: (Double) -> Double = { t in input.baro.first { $0.t >= t - 1 }?.height ?? input.baro.first?.height ?? 0 }

        if let r = still, imu[r.lowerBound].t - start <= tuning.initStandstillWithin {
            let i0 = r.lowerBound, t0 = imu[i0].t
            let k = gnss.firstIndex { $0.t >= t0 - 2 } ?? 0
            var p0 = gnss[k].position
            var sig = abs(gnss[k].t - t0) < 5 ? gnss[k].sigma : V(1e3, 1e3, 1e3)
            if let h = startHeight(gnss, at: t0, tuning: tuning) { p0.z = h.up; sig.z = h.sigma }
            let v = tuning.initVelocity * tuning.initVelocity
            return Init(i0: i0, tilt: SO3.matrix(imu[i0].q), bg: bg, p0: p0, sigP0: sig, bb0: p0.z - h0(t0),
                        v0: .zero, covV0: simd_double3x3(diagonal: V(v, v, v)), standstill: true)
        }

        // Start in Fahrt
        let t0 = start
        let vv = tuning.initVerticalVelocity * tuning.initVerticalVelocity
        var v0 = V.zero
        var cov = simd_double3x3(diagonal: V(repeating: tuning.initVelocityUnknown * tuning.initVelocityUnknown))
        if let m = gnss.filter({ $0.hasVelocity }).min(by: { abs($0.t - t0) < abs($1.t - t0) }),
           abs(m.t - t0) <= tuning.initGpsMaxGap {
            // Tempo kann sich bis zum Start geändert haben
            let grow = pow(tuning.initSpeedChange * abs(m.t - t0), 2)
            v0 = V(m.velocity.x, m.velocity.y, 0)
            cov = simd_double3x3(rows: [V(m.velocityCov.x + grow, m.velocityCov.y, 0),
                                        V(m.velocityCov.y, m.velocityCov.z + grow, 0),
                                        V(0, 0, vv)])
        }
        let near = gnss.min { abs($0.t - t0) < abs($1.t - t0) }!
        let dt = t0 - near.t
        var p0 = near.position + V(v0.x, v0.y, 0) * dt
        let sv = V(cov[0, 0], cov[1, 1], cov[2, 2])
        var sig = abs(dt) < 5
            ? V((near.sigma.x * near.sigma.x + sv.x * dt * dt).squareRoot(),
                (near.sigma.y * near.sigma.y + sv.y * dt * dt).squareRoot(),
                (near.sigma.z * near.sigma.z + sv.z * dt * dt).squareRoot())
            : V(1e3, 1e3, 1e3)
        if let h = startHeight(gnss, at: t0, tuning: tuning) { p0.z = h.up; sig.z = h.sigma }
        return Init(i0: 0, tilt: SO3.matrix(imu[0].q), bg: bg, p0: p0, sigP0: sig, bb0: p0.z - h0(t0),
                    v0: v0, covV0: cov, standstill: false)
    }

    /// Ein Durchlauf des Vorwärtsfilters, optional mit Knoten für die Glättung.
    static func forward(_ input: FusionInput, inc: [Increment], zupt: [Bool], ini: Init, yaw: Double,
                        gravity: Double, tuning: FusionTuning, store: Bool, stop: Double?) -> Run {
        let imu = input.imu
        var f = Eskf(gravity: gravity, tuning: tuning)
        // Anfangslage: Neigung von Apple, Gier = Hypothese (Apples Referenz hat eine beliebige Nordrichtung)
        f.R = SO3.rotZ(yaw) * ini.tilt
        f.p = ini.p0
        f.v = ini.v0
        f.bg = ini.bg
        f.bb = ini.bb0
        let rp = tuning.initRollPitchDeg * .pi / 180, yw = tuning.initYawDeg * .pi / 180
        let attNav = simd_double3x3(diagonal: V(rp * rp, rp * rp, yw * yw))
        let attBody = f.R.transpose * attNav * f.R
        var P = Matrix(rows: Eskf.n, cols: Eskf.n)
        for i in 0..<3 {
            P[i, i] = ini.sigP0[i] * ini.sigP0[i]
            P[9 + i, 9 + i] = tuning.initAccBias * tuning.initAccBias
            let gb = tuning.attitudeSource == .apple ? tuning.initGyroBiasApple : tuning.initGyroBiasGyro
            P[12 + i, 12 + i] = gb * gb
        }
        Eskf.set(&P, 3, 3, ini.covV0)
        Eskf.set(&P, 6, 6, attBody)
        let sb = ini.sigBaroBias ?? tuning.initBaroBias
        P[15, 15] = sb * sb
        f.P = P

        let out = Run()
        var rejP = 0, rejV = 0, rejB = 0
        var Phi = Matrix.identity(Eskf.n)
        let zero = [Double](repeating: 0, count: Eskf.n)

        func addNode(_ t: Double, _ Pm: Matrix, _ d: [Double]) {
            out.nodeT.append(t); out.nodePm.append(Pm); out.nodePp.append(f.P)
            out.nodePhi.append(Phi); out.nodeD.append(d)
            Phi = Matrix.identity(Eskf.n)
        }
        func addDense(_ t: Double) {
            let sig = V(f.P[0, 0].squareRoot(), f.P[1, 1].squareRoot(), f.P[2, 2].squareRoot())
            out.dense.append((t, f.p, f.v, f.R, out.nodeT.count - 1, sig, f.bb))
        }
        func add(_ d: inout [Double], _ dx: [Double]) { for i in 0..<Eskf.n { d[i] += dx[i] } }

        func gnssUpdate(_ m: FusionInput.Gnss) -> [Double] {
            var d = zero
            let s = m.sigma * tuning.gpsPositionScale
            let y = [m.position.x - f.p.x, m.position.y - f.p.y, m.position.z - f.p.z]
            if rejP >= tuning.maxConsecutiveRejects {
                out.quality.gateEscapes = (out.quality.gateEscapes ?? 0) + 1
                // Notausgang: GPS liegt dauerhaft woanders. Positionsunsicherheit auf die Abweichung
                // aufblähen, damit der Filter neu einrastet statt nur jede sechste Messung zu nehmen.
                for k in 0..<3 { f.P[k, k] += y[k] * y[k] }
            }
            let r = f.update(innovation: y, H: Eskf.hPosition, noise: .diagonal([s.x * s.x, s.y * s.y, s.z * s.z]),
                             gate: rejP < tuning.maxConsecutiveRejects)
            out.score += min(r.nis, Eskf.chi2[3]!) + r.logDetS
            if let dx = r.dx { rejP = 0; out.quality.gpsAccepted += 1; add(&d, dx) } else { rejP += 1; out.quality.gpsRejected += 1 }
            if tuning.gpsUseVelocity, m.hasVelocity {
                let c = m.velocityCov
                let yv = [m.velocity.x - f.v.x, m.velocity.y - f.v.y]
                if rejV >= tuning.maxConsecutiveRejects {
                    out.quality.gateEscapes = (out.quality.gateEscapes ?? 0) + 1
                    // Notausgang wie bei der Position: Unsicherheit der Geschwindigkeit aufblähen
                    for k in 0..<2 { f.P[3 + k, 3 + k] += yv[k] * yv[k] }
                }
                let rv = f.update(innovation: yv, H: Eskf.hVelocity2D,
                                  noise: Matrix(rows: 2, cols: 2, data: [c.x, c.y, c.y, c.z]),
                                  gate: rejV < tuning.maxConsecutiveRejects)
                out.score += min(rv.nis, Eskf.chi2[2]!) + rv.logDetS
                if let dx = rv.dx { rejV = 0; out.quality.velocityAccepted += 1; add(&d, dx) } else { rejV += 1; out.quality.velocityRejected += 1 }
            }
            return d
        }

        func baroUpdate(_ b: FusionInput.Baro) -> [Double] {
            let y = [b.height - (f.p.z - f.bb)]
            let r = f.update(innovation: y, H: Eskf.hBaro, noise: .diagonal([tuning.baroSigma * tuning.baroSigma]),
                             gate: rejB < tuning.maxConsecutiveRejects)
            if let dx = r.dx { rejB = 0; return dx }
            rejB += 1
            return zero
        }

        func groundUpdate(_ m: FusionInput.Ground) -> [Double] {
            let r = f.update(innovation: [m.up - f.p.z], H: Eskf.hHeight, noise: .diagonal([m.sigma * m.sigma]), gate: true)
            guard let dx = r.dx else { return zero }
            out.quality.groundUpdates = (out.quality.groundUpdates ?? 0) + 1
            return dx
        }

        // Ereignisse (GPS, Barometer nur wo es zum GPS passt, Gelände) nach Zeit
        enum Meas { case gnss(FusionInput.Gnss), baro(FusionInput.Baro), ground(FusionInput.Ground) }
        var meas: [(t: Double, m: Meas)] = input.gnss.map { ($0.t, .gnss($0)) }
            + input.baro.filter(\.usable).map { ($0.t, .baro($0)) }
            + input.ground.map { ($0.t, .ground($0)) }
        meas.sort { $0.t < $1.t }
        let t0 = imu[ini.i0].t
        var mi = meas.firstIndex { $0.t > t0 } ?? meas.count
        if store { addNode(t0, f.P, zero); addDense(t0) }
        var nextNode = t0 + 1 / tuning.nodeRate
        var nextDense = t0 + 1 / tuning.outputRate
        var lastZupt = -Double.infinity
        let zuptDt = 1 / tuning.zuptRate
        let zaruNoise = tuning.zaruSigma * tuning.zaruSigma

        // Summen der Drehinkremente für ZARU über ein Fenster (einzelne Inkremente rauschen zu stark)
        var cumTheta = [V.zero], cumT = [0.0]
        cumTheta.reserveCapacity(inc.count + 1); cumT.reserveCapacity(inc.count + 1)
        for s in inc { cumTheta.append(cumTheta.last! + s.dtheta); cumT.append(cumT.last! + s.dt) }
        let zaruSpan = max(1, Int((tuning.staticWindow * Double(imu.count - 1) / max(imu.last!.t - imu.first!.t, 1e-3)).rounded()))

        var i = ini.i0 + 1
        while i < imu.count {
            let ta = imu[i - 1].t, tb = imu[i].t
            if let stop, ta > stop { break }
            let step = inc[i - 1]
            let dt = step.dt
            var tcur = ta
            while mi < meas.count, meas[mi].t <= tb {
                let tm = meas[mi].t
                if tm > tcur {
                    let a = (tm - tcur) / dt
                    Phi = f.predict(dtheta: step.dtheta * a, dv: step.dv * a, dp: step.dp * (a * a), dt: tm - tcur) * Phi
                    tcur = tm
                }
                let Pm = f.P
                let d: [Double]
                switch meas[mi].m {
                case .gnss(let g): d = gnssUpdate(g)
                case .baro(let b): d = baroUpdate(b)
                case .ground(let g): d = groundUpdate(g)
                }
                if store { addNode(tm, Pm, d); addDense(tm) }
                mi += 1
            }
            if tb > tcur {
                let a = (tb - tcur) / dt
                Phi = f.predict(dtheta: step.dtheta * a, dv: step.dv * a, dp: step.dp * (a * a), dt: tb - tcur) * Phi
            }
            let Pm = f.P
            var d = zero
            var node = false
            if zupt[i], tb - lastZupt >= zuptDt {
                let rz = f.update(innovation: [-f.v.x, -f.v.y, -f.v.z], H: Eskf.hVelocity3D,
                                  noise: .diagonal([tuning.zuptSigma * tuning.zuptSigma, tuning.zuptSigma * tuning.zuptSigma,
                                                    tuning.zuptSigma * tuning.zuptSigma]), gate: false)
                if let dx = rz.dx { add(&d, dx) }
                // ZARU: gemessene Drehung (Apple-Lage bzw. Gyro, über das Stillstandsfenster gemittelt) ≈ Bias
                let j = max(0, i - zaruSpan)
                let span = cumT[i] - cumT[j]
                let w = span > 0 ? (cumTheta[i] - cumTheta[j]) / span : .zero
                let wn = zaruNoise + tuning.gyroNoise * tuning.gyroNoise / max(span, 1e-3)
                let rw = f.update(innovation: [w.x - f.bg.x, w.y - f.bg.y, w.z - f.bg.z], H: Eskf.hGyroBias,
                                  noise: .diagonal([wn, wn, wn]), gate: false)
                if let dx = rw.dx { add(&d, dx) }
                lastZupt = tb
                out.quality.zuptUpdates += 1
                node = true
            }
            if tb >= nextNode {
                node = true
                nextNode += 1 / tuning.nodeRate
            }
            if store {
                if node { addNode(tb, Pm, d) }
                if tb >= nextDense {
                    addDense(tb)
                    nextDense += 1 / tuning.outputRate
                }
            }
            if (i - ini.i0) % 2000 == 0 { f.R = SO3.orthonormalize(f.R) }
            i += 1
        }
        return out
    }

    /// Spezifische Kraft der IMU je Ausgabeschritt: gemittelt, mit der geglätteten Lage nach ENU gedreht,
    /// zerlegt in quer zur Fahrtrichtung (links positiv) und nach oben (FUSION_PLAN 10, Nacharbeit 4).
    static func addImuForces(_ samples: inout [FusedRun.Sample], imu: [FusionInput.Imu]) {
        guard samples.count > 1 else { return }
        var j = 0
        for i in samples.indices {
            let s = samples[i]
            let lo = i > 0 ? (samples[i - 1].t + s.t) / 2 : s.t - 0.02
            let hi = i + 1 < samples.count ? (s.t + samples[i + 1].t) / 2 : s.t + 0.02
            while j < imu.count, imu[j].t < lo { j += 1 }
            var f = V.zero, count = 0, m = j
            while m < imu.count, imu[m].t < hi { f += imu[m].f; count += 1; m += 1 }
            let speed = s.horizontalSpeed
            guard count > 0, speed >= 0.5 else { continue }
            let fn = SO3.matrix(s.attitude) * (f / Double(count))
            samples[i].imuForceLateral = (-s.vNorth * fn.x + s.vEast * fn.y) / speed
            samples[i].imuForceUp = fn.z
        }
    }

    // MARK: Glättung (RTS über die Knoten)

    static func smooth(_ run: Run, tuning: FusionTuning) -> [FusedRun.Sample] {
        let N = run.nodeT.count
        var e = [[Double]](repeating: [Double](repeating: 0, count: Eskf.n), count: N)
        var psDiag = [[Double]](repeating: [Double](repeating: 0, count: Eskf.n), count: N)
        var Ps = run.nodePp[N - 1]
        psDiag[N - 1] = Ps.diagonalValues
        for k in stride(from: N - 2, through: 0, by: -1) {
            let Pm1 = run.nodePm[k + 1], Phi1 = run.nodePhi[k + 1], Ppk = run.nodePp[k]
            // C = Ppk Φᵀ Pm1⁻¹ = (Pm1⁻¹ Φ Ppk)ᵀ
            guard let X = Matrix.solveSPD(Pm1, Phi1 * Ppk) else {
                e[k] = e[k + 1]; psDiag[k] = Ppk.diagonalValues; Ps = Ppk; continue
            }
            let C = X.transposed
            var next = e[k + 1]
            for i in 0..<Eskf.n { next[i] += run.nodeD[k + 1][i] }
            e[k] = C.times(next)
            Ps = (Ppk + C * (Ps - Pm1) * C.transposed).symmetrized
            psDiag[k] = Ps.diagonalValues
        }

        var out: [FusedRun.Sample] = []
        out.reserveCapacity(run.dense.count)
        for d in run.dense {
            let k = max(d.node, 0)
            var corr = e[k]
            var pd = psDiag[k]
            if k + 1 < N {
                let span = run.nodeT[k + 1] - run.nodeT[k]
                let a = span > 1e-9 ? min(max((d.t - run.nodeT[k]) / span, 0), 1) : 0
                for i in 0..<Eskf.n {
                    corr[i] = (1 - a) * e[k][i] + a * (e[k + 1][i] + run.nodeD[k + 1][i])
                    pd[i] = (1 - a) * psDiag[k][i] + a * psDiag[k + 1][i]
                }
            }
            let p = d.p + V(corr[0], corr[1], corr[2])
            let v = d.v + V(corr[3], corr[4], corr[5])
            let R = d.R * SO3.exp(V(corr[6], corr[7], corr[8]))
            run.endBaroBias = d.bb + corr[15]
            out.append(FusedRun.Sample(t: d.t, east: p.x, north: p.y, up: p.z, vEast: v.x, vNorth: v.y, vUp: v.z,
                                       attitude: SO3.quaternion(R),
                                       sigmaEast: max(pd[0], 0).squareRoot(), sigmaNorth: max(pd[1], 0).squareRoot(),
                                       sigmaUp: max(pd[2], 0).squareRoot(), bodySpeed: 0))
        }
        // Dichte Einträge zur selben Zeit (Messung und IMU-Schritt) zusammenlegen
        var unique: [FusedRun.Sample] = []
        for s in out where unique.last.map({ s.t - $0.t > 1e-6 }) ?? true { unique.append(s) }
        unique = resample(unique, rate: tuning.outputRate)
        // Körpertempo: Vektor über 2 s mitteln, dann Betrag (Betrag zuerst zählt das Pendeln mit)
        let half = tuning.bodySpeedWindow / 2
        var lo = 0, hi = 0, se = 0.0, sn = 0.0
        for i in unique.indices {
            let t = unique[i].t
            while hi < unique.count, unique[hi].t <= t + half { se += unique[hi].vEast; sn += unique[hi].vNorth; hi += 1 }
            while unique[lo].t < t - half { se -= unique[lo].vEast; sn -= unique[lo].vNorth; lo += 1 }
            let n = Double(hi - lo)
            unique[i].bodySpeed = ((se / n) * (se / n) + (sn / n) * (sn / n)).squareRoot()
        }
        return unique
    }

    /// Gleichmäßiges Raster mit `rate` Hz ab dem ersten Punkt. Die dichten Punkte liegen auf IMU-Messungen und
    /// GPS-/Barometer-Zeiten (0–50 ms auseinander, je nach Rundung der Zeitstempel); die Schwunganalyse rechnet
    /// aber mit festem Schritt. Ort kubisch (Hermite mit den Geschwindigkeiten), Rest linear, Lage per nlerp.
    static func resample(_ s: [FusedRun.Sample], rate: Double) -> [FusedRun.Sample] {
        guard s.count > 1, rate > 0, let first = s.first, let last = s.last else { return s }
        let count = Int(((last.t - first.t) * rate + 1e-6).rounded(.down)) + 1
        var out: [FusedRun.Sample] = []
        out.reserveCapacity(count)
        var j = 0
        for k in 0..<count {
            let t = first.t + Double(k) / rate
            while j + 2 < s.count, s[j + 1].t <= t { j += 1 }
            let a = s[j], b = s[j + 1]
            let h = b.t - a.t
            let x = min(max((t - a.t) / h, 0), 1)
            func lin(_ u: Double, _ v: Double) -> Double { u + (v - u) * x }
            func hermite(_ p0: Double, _ v0: Double, _ p1: Double, _ v1: Double) -> Double {
                let x2 = x * x, x3 = x2 * x
                return (2 * x3 - 3 * x2 + 1) * p0 + (x3 - 2 * x2 + x) * h * v0
                    + (3 * x2 - 2 * x3) * p1 + (x3 - x2) * h * v1
            }
            let qa = a.attitude, qb = b.attitude
            // q und −q sind dieselbe Lage: kürzeren Weg nehmen
            let sign = qa.x * qb.x + qa.y * qb.y + qa.z * qb.z + qa.w * qb.w < 0 ? -1.0 : 1.0
            let q = Quaternion(x: lin(qa.x, sign * qb.x), y: lin(qa.y, sign * qb.y),
                               z: lin(qa.z, sign * qb.z), w: lin(qa.w, sign * qb.w)).normalized
            out.append(FusedRun.Sample(
                t: t, east: hermite(a.east, a.vEast, b.east, b.vEast), north: hermite(a.north, a.vNorth, b.north, b.vNorth),
                up: hermite(a.up, a.vUp, b.up, b.vUp),
                vEast: lin(a.vEast, b.vEast), vNorth: lin(a.vNorth, b.vNorth), vUp: lin(a.vUp, b.vUp), attitude: q,
                sigmaEast: lin(a.sigmaEast, b.sigmaEast), sigmaNorth: lin(a.sigmaNorth, b.sigmaNorth),
                sigmaUp: lin(a.sigmaUp, b.sigmaUp), bodySpeed: 0))
        }
        return out
    }
}
