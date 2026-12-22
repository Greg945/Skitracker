import Foundation
import simd

/// Schwellwerte der Schwunganalyse (FUSION_PLAN 6.2). Teil von `TrackingTuning`.
/// DEVICE-VERIFY: mit Video echter Abfahrten prüfen (Anzahl, Dauer, grobe Kurvenlage).
nonisolated struct TurnTuning: Codable, Hashable, Sendable {
    /// Tiefpass (Butterworth 2. Ordnung, vor- und rückwärts), Hz
    var lowPassHz = 1.5
    /// Tempo: Geschwindigkeitsvektor über so viele Sekunden mitteln
    var velocityWindow = 0.3
    /// Kantenwechsel-Hysterese der Drehrate, rad/s
    var hysteresis = 0.15
    /// Kürzere Schwünge mit dem Nachbarn verschmelzen, s
    var minTurnDuration = 0.4
    /// Darunter (m/s) ist es kein Schwung (Stehen, Schieben)
    var minSpeed = 3.0
    /// Kurvenlage, ab der ein Schwung zählt, Grad
    var minLean = 10.0
    /// „Stark aufgekantet“ ab, Grad (Schätzung)
    var strongLean = 35.0
    /// Kurvenlage aus v·ω und aus der Querkraft weichen stärker ab → Schwung unsicher, Grad
    var crossCheckLean = 10.0
    /// Verhältnis Bahn-/iPhone-Drehrate nur mit so viel Kurvenfahrt schätzen, s
    var bodyTurnRatioMinSeconds = 20.0
    /// Stil: Kurzschwung bis / Weitschwung ab (Radius m, Dauer s)
    var shortRadius = 12.0
    var shortDuration = 1.6
    var longRadius = 25.0
    var longDuration = 3.0

    static let standard = TurnTuning()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var t = TurnTuning()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        t.lowPassHz = value(.lowPassHz, t.lowPassHz)
        t.velocityWindow = value(.velocityWindow, t.velocityWindow)
        t.hysteresis = value(.hysteresis, t.hysteresis)
        t.minTurnDuration = value(.minTurnDuration, t.minTurnDuration)
        t.minSpeed = value(.minSpeed, t.minSpeed)
        t.minLean = value(.minLean, t.minLean)
        t.strongLean = value(.strongLean, t.strongLean)
        t.crossCheckLean = value(.crossCheckLean, t.crossCheckLean)
        t.bodyTurnRatioMinSeconds = value(.bodyTurnRatioMinSeconds, t.bodyTurnRatioMinSeconds)
        self = t
    }
}

/// Ein Schwung (von Kantenwechsel zu Kantenwechsel).
nonisolated struct Turn: Hashable, Sendable, Identifiable {
    enum Direction: String, Sendable { case left, right }

    var index: Int
    var direction: Direction
    /// Sekunden ab `FusedRun.startDate`
    var start: Double
    var end: Double
    /// Indizes in `FusedRun.samples` (inklusive)
    var startSample: Int
    var endSample: Int
    var distance: Double
    var altitudeLoss: Double
    /// Radius im Scheitel (v/|ω| bei der stärksten Kurvenlage); kleinster Radius
    var radius: Double
    var minRadius: Double
    /// Kurvenlage atan(v·ω / (g·cos Hangneigung)), Spitze und Mittel (Grad, Betrag); ohne Höhenmodell
    /// atan(v·ω/g)
    var peakLean: Double
    var meanLean: Double
    /// Gegenprobe aus der Querkraft atan(f_quer / (f_oben · cos Hangneigung)), Spitze, Grad (gleiche Bezugsebene
    /// wie `peakLean`): aus den IMU-Rohdaten, wenn die
    /// Fusion sie gespeichert hat (`forceFromImu`), sonst aus der Bahn (dann nicht unabhängig)
    var forceLean: Double
    var forceFromImu = false
    /// Lagen weichen ab: Wert unsicher
    var uncertain: Bool
    /// Höchste Gesamtlast, g
    var peakG: Double
    var speedIn: Double
    var speedOut: Double
    /// Zeit mit kleiner Drehrate um den Kantenwechsel am Anfang, s
    var edgeChange: Double
    /// Kleinste senkrechte Last am Kantenwechsel, g (< 1 = Entlastung)
    var unloading: Double
    /// Neigung der Bahn aus Höhe und Strecke, Grad
    var slope: Double
    /// Hangneigung des Geländes im Scheitel (Höhenmodell, Phase 7), Grad; nil ohne Modell
    var terrainSlope: Double? = nil

    var id: Int { index }
    var duration: Double { end - start }
    var speedLoss: Double { speedIn - speedOut }
    var mid: Double { (start + end) / 2 }
}

/// Schwunganalyse einer fusionierten Abfahrt (FUSION_PLAN 6.2).
///
/// Abweichung vom Plan (Docs/FUSION_PLAN.md Abschnitt 10): Schwunggrenzen, Radius und Kurvenlage kommen
/// aus der **Krümmung der Bahn** (Drehrate des geglätteten Geschwindigkeitsvektors), nicht aus der
/// Drehrate des iPhones. Der Oberkörper dreht beim Skifahren nur teilweise mit (Simulation: 35 %);
/// r = v/ω mit der Rumpf-Drehrate wäre dreimal zu groß.
nonisolated struct TurnReport: Hashable, Sendable {
    enum Style: String, Sendable { case short, medium, long, mixed }

    var turns: [Turn]
    /// 0–100 %: 100 = alle Schwünge gleich lang (1 − Variationskoeffizient der Dauern)
    var rhythm: Double?
    var style: Style
    /// Anteil der Schwünge mit Kurvenlage ≥ `strongLean`
    var strongShare: Double
    var leftCount: Int
    var rightCount: Int
    /// Mittelwerte je Seite (nil = keine Schwünge auf dieser Seite)
    var leftLean: Double?, rightLean: Double?
    var leftRadius: Double?, rightRadius: Double?
    var leftDuration: Double?, rightDuration: Double?
    /// Kurvenlage je Abtastung (Grad, mit Vorzeichen, positiv = links), für die Einfärbung der Karte.
    var leanTrack: [Double]

    /// Unterschied links − rechts der mittleren Kurvenlage (Grad); ≈ 0 = symmetrisch.
    var leanSymmetry: Double? { leftLean.flatMap { l in rightLean.map { l - $0 } } }
    var radiusSymmetry: Double? { leftRadius.flatMap { l in rightRadius.map { l - $0 } } }
    var durationSymmetry: Double? { leftDuration.flatMap { l in rightDuration.map { l - $0 } } }

    var averageLean: Double? { turns.isEmpty ? nil : turns.map(\.peakLean).reduce(0, +) / Double(turns.count) }
    var averageRadius: Double? { turns.isEmpty ? nil : Self.median(turns.map(\.radius)) }
    var averageDuration: Double? { turns.isEmpty ? nil : turns.map(\.duration).reduce(0, +) / Double(turns.count) }
    /// Mittlere Hangneigung des Geländes (Höhenmodell), Grad
    var averageTerrainSlope: Double? {
        let v = turns.compactMap(\.terrainSlope)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    static func median(_ v: [Double]) -> Double {
        let s = v.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

nonisolated enum TurnSegmentation {
    static func analyze(_ run: FusedRun, tuning: TurnTuning = .standard, terrain: (any ElevationModel)? = nil) -> TurnReport {
        let s = run.samples
        let empty = TurnReport(turns: [], rhythm: nil, style: .mixed, strongShare: 0, leftCount: 0, rightCount: 0,
                               leanTrack: [Double](repeating: 0, count: s.count))
        guard let k = kinematics(s, tuning: tuning) else { return empty }
        let n = s.count, dt = k.dt
        let g = LocalFrame.normalGravity(latitude: run.frame.latitude, altitude: run.frame.altitude)
        let speed = k.speed, omega = k.omega, aLat = k.aLat, aUp = k.aUp
        var lean = [Double](repeating: 0, count: n)
        for i in 0..<n where speed[i] >= tuning.minSpeed {
            lean[i] = atan(speed[i] * omega[i] / g) * 180 / .pi
        }
        // Gegenprobe: Querkraft aus der IMU (spezifische Kraft, mit der geglätteten Lage gedreht), sonst aus der Bahn
        let imuCount = s.count { $0.imuForceLateral != nil }
        let fromImu = imuCount > n / 2
        let fLat: [Double], fUp: [Double]
        if fromImu {
            fLat = lowPass(s.indices.map { s[$0].imuForceLateral ?? aLat[$0] }, cutoff: tuning.lowPassHz, dt: dt)
            fUp = lowPass(s.indices.map { s[$0].imuForceUp ?? (g + aUp[$0]) }, cutoff: tuning.lowPassHz, dt: dt)
        } else {
            fLat = aLat
            fUp = aUp.map { g + $0 }
        }

        // 3. Schwünge: Seite nach Drehrate mit Hysterese; Grenze = letzter Nulldurchgang. Nach einem Halt
        //    beginnt der erste Schwung frühestens beim Losfahren (sonst läge der Nulldurchgang vor dem Halt).
        var ranges: [(Int, Int)] = []
        var side = 0, lastZero = 0, turnStart = 0, movingSince = 0
        for i in 1..<n {
            if (omega[i - 1] > 0) != (omega[i] > 0) { lastZero = i }
            let moving = speed[i] >= tuning.minSpeed
            if moving, speed[i - 1] < tuning.minSpeed { movingSince = i }
            var newSide = side
            if !moving { newSide = 0 }
            else if omega[i] > tuning.hysteresis { newSide = 1 }
            else if omega[i] < -tuning.hysteresis { newSide = -1 }
            guard newSide != side else { continue }
            let edge = newSide == 0 ? i : max(side == 0 ? max(lastZero, movingSince) : lastZero, turnStart)
            if side != 0, edge > turnStart { ranges.append((turnStart, edge)) }
            turnStart = edge
            side = newSide
        }
        if side != 0, n - 1 > turnStart { ranges.append((turnStart, n - 1)) }
        // 4. sehr kurze verschmelzen
        var merged: [(Int, Int)] = []
        for r in ranges {
            if let last = merged.last, Double(r.1 - r.0) * dt < tuning.minTurnDuration, last.1 == r.0 {
                merged[merged.count - 1].1 = r.1
            } else {
                merged.append(r)
            }
        }

        var turns: [Turn] = []
        for (a, b) in merged {
            let seg = a...b
            let peakIdx = seg.max { abs(lean[$0]) < abs(lean[$1]) } ?? a
            // Hangneigung im Scheitel (Höhenmodell): Kurvenlage gegen die Hangnormale, atan(v·ω / (g·cos θ))
            let terrainSlope = terrain.flatMap { model in
                let c = run.coordinate(of: s[peakIdx])
                return model.slope(latitude: c.latitude, longitude: c.longitude)?.degrees
            }
            let cosSlope = cos((terrainSlope ?? 0) * .pi / 180)
            func onSlope(_ l: Double) -> Double { atan(tan(abs(l) * .pi / 180) / cosSlope) * 180 / .pi }
            let peak = onSlope(lean[peakIdx])
            guard peak >= tuning.minLean else { continue }
            let direction: Turn.Direction = lean[peakIdx] >= 0 ? .left : .right
            // Radius im Scheitel: v/|ω| genau bei der stärksten Kurvenlage. ω ist schon tiefpassgefiltert; ein Median
            // über die Nachbarn mittelt kein Rauschen mehr weg, macht den Radius aber gut 1 % zu groß.
            let apex: Double? = abs(omega[peakIdx]) > 1e-3 && speed[peakIdx] >= tuning.minSpeed
                ? speed[peakIdx] / abs(omega[peakIdx]) : nil
            let allRadii = seg.compactMap { i -> Double? in
                abs(omega[i]) > 0.05 && speed[i] >= tuning.minSpeed ? speed[i] / abs(omega[i]) : nil
            }
            var distance = 0.0
            for i in (a + 1)...b { distance += speed[i] * dt }
            // Gegenprobe auf derselben Bezugsebene wie die Hauptrechnung (Hangnormale, KORREKTUR2 4.1):
            // tan = f_quer / (f_oben · cos θ), sonst weichen beide in 30°-Gelände um rund 4° ab.
            let forceLean = onSlope(seg.map { abs(atan2(fLat[$0], fUp[$0])) * 180 / .pi }.max() ?? 0)
            let peakG = seg.map { i in
                ((aLat[i] * aLat[i]) + (g + aUp[i]) * (g + aUp[i])).squareRoot() / g
            }.max() ?? 1
            // Kantenwechsel: Zeit um den Anfang mit kleiner Drehrate
            var lo = a, hi = a
            while lo > 0, abs(omega[lo - 1]) < tuning.hysteresis, a - lo < Int(1 / dt) { lo -= 1 }
            while hi < b, abs(omega[hi]) < tuning.hysteresis { hi += 1 }
            let window = max(0, a - Int(0.3 / dt))...min(n - 1, a + Int(0.3 / dt))
            let unloading = window.map { (g + aUp[$0]) / g }.min() ?? 1
            let loss = s[a].up - s[b].up
            turns.append(Turn(
                index: turns.count + 1, direction: direction, start: s[a].t, end: s[b].t, startSample: a, endSample: b,
                distance: distance, altitudeLoss: loss,
                radius: apex ?? allRadii.min() ?? 0,
                minRadius: allRadii.min() ?? 0,
                peakLean: peak, meanLean: seg.map { onSlope(lean[$0]) }.reduce(0, +) / Double(seg.count),
                forceLean: forceLean, forceFromImu: fromImu, uncertain: abs(forceLean - peak) > tuning.crossCheckLean,
                peakG: peakG, speedIn: speed[a], speedOut: speed[b],
                edgeChange: Double(hi - lo) * dt, unloading: unloading,
                slope: distance > 1 ? atan(max(loss, 0) / distance) * 180 / .pi : 0,
                terrainSlope: terrainSlope))
        }

        // 5. je Abfahrt
        func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        let left = turns.filter { $0.direction == .left }, right = turns.filter { $0.direction == .right }
        var rhythm: Double?
        if turns.count >= 3, let m = mean(turns.map(\.duration)), m > 0 {
            let sd = (turns.map { ($0.duration - m) * ($0.duration - m) }.reduce(0, +) / Double(turns.count)).squareRoot()
            rhythm = max(0, min(100, 100 * (1 - sd / m)))
        }
        let shortCount = turns.count { $0.radius < tuning.shortRadius || $0.duration < tuning.shortDuration }
        let longCount = turns.count { $0.radius > tuning.longRadius && $0.duration > tuning.longDuration }
        let style: TurnReport.Style
        if turns.isEmpty { style = .mixed }
        else if Double(shortCount) / Double(turns.count) >= 0.6 { style = .short }
        else if Double(longCount) / Double(turns.count) >= 0.6 { style = .long }
        else if Double(shortCount + longCount) / Double(turns.count) <= 0.4 { style = .medium }
        else { style = .mixed }
        return TurnReport(
            turns: turns, rhythm: rhythm, style: style,
            strongShare: turns.isEmpty ? 0 : Double(turns.count { $0.peakLean >= tuning.strongLean }) / Double(turns.count),
            leftCount: left.count, rightCount: right.count,
            leftLean: mean(left.map(\.peakLean)), rightLean: mean(right.map(\.peakLean)),
            leftRadius: left.isEmpty ? nil : TurnReport.median(left.map(\.radius)),
            rightRadius: right.isEmpty ? nil : TurnReport.median(right.map(\.radius)),
            leftDuration: mean(left.map(\.duration)), rightDuration: mean(right.map(\.duration)),
            leanTrack: lean)
    }

    // MARK: Bahn

    struct Kinematics {
        var dt: Double
        var speed: [Double]
        /// Drehrate der Bahn (Fahrtrichtung), rad/s, positiv = links; tiefpassgefiltert
        var omega: [Double]
        /// Querbeschleunigung (positiv = links) und senkrechte Beschleunigung, m/s², tiefpassgefiltert
        var aLat: [Double]
        var aUp: [Double]
    }

    /// Tempo, Drehrate und Beschleunigungen der geglätteten Bahn (Schritte 1–2 der Analyse).
    static func kinematics(_ s: [FusedRun.Sample], tuning: TurnTuning) -> Kinematics? {
        guard s.count > 20 else { return nil }
        let n = s.count
        let dt = (s[n - 1].t - s[0].t) / Double(n - 1)
        guard dt > 0 else { return nil }
        // 1. Geschwindigkeitsvektor mitteln (Pendeln des Rumpfs heraus), Beschleunigung daraus
        let half = max(1, Int((tuning.velocityWindow / dt / 2).rounded()))
        let mean = { (x: [Double]) in restored(x) { boxMean($0, half: half) } }
        let vE = mean(s.map(\.vEast)), vN = mean(s.map(\.vNorth)), vU = mean(s.map(\.vUp))
        let aE = derivative(vE, dt: dt), aN = derivative(vN, dt: dt), aU = derivative(vU, dt: dt)
        var speed = [Double](repeating: 0, count: n), omega = [Double](repeating: 0, count: n)
        var aLat = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let v2 = vE[i] * vE[i] + vN[i] * vN[i]
            speed[i] = v2.squareRoot()
            guard speed[i] >= 0.5 else { continue }
            let cross = vE[i] * aN[i] - vN[i] * aE[i]          // positiv = Linkskurve
            omega[i] = cross / v2
            aLat[i] = cross / speed[i]
        }
        // 2. nullphasig tiefpassen
        return Kinematics(dt: dt, speed: speed, omega: lowPass(omega, cutoff: tuning.lowPassHz, dt: dt),
                          aLat: lowPass(aLat, cutoff: tuning.lowPassHz, dt: dt),
                          aUp: lowPass(aU, cutoff: tuning.lowPassHz, dt: dt))
    }

    /// Wie stark das iPhone (Oberkörper) die Kurven mitdreht: Verhältnis Drehrate der Bahn zu Drehrate des
    /// iPhones um die Senkrechte (RMS über die Fahrt, beide gleich gefiltert). 1 = dreht voll mit, ≈ 3 = nur
    /// ein Drittel. Für die Live-Kurvenlage (FUSION_PLAN 10, Nacharbeit 2). nil bei zu wenig Kurvenfahrt.
    /// `imu`: Rohdaten der Fusion (Zeit in s ab `run.startDate`, Lage mit senkrechter z-Achse).
    static func bodyTurnRatio(_ run: FusedRun, imu: [FusionInput.Imu], tuning: TurnTuning = .standard) -> Double? {
        let s = run.samples
        guard let k = kinematics(s, tuning: tuning), !imu.isEmpty else { return nil }
        // Drehrate des iPhones um die Senkrechte, je Ausgabeschritt gemittelt
        var phone = [Double](repeating: 0, count: s.count)
        var j = 0
        for i in s.indices {
            let lo = s[i].t - k.dt / 2, hi = s[i].t + k.dt / 2
            while j < imu.count, imu[j].t < lo { j += 1 }
            var sum = 0.0, count = 0
            var m = j
            while m < imu.count, imu[m].t < hi {
                sum += (SO3.matrix(imu[m].q) * imu[m].w).z
                count += 1
                m += 1
            }
            phone[i] = count > 0 ? sum / Double(count) : (i > 0 ? phone[i - 1] : 0)
        }
        phone = lowPass(phone, cutoff: tuning.lowPassHz, dt: k.dt)
        var sp = 0.0, sb = 0.0, turning = 0
        for i in s.indices where k.speed[i] >= tuning.minSpeed {
            sp += k.omega[i] * k.omega[i]
            sb += phone[i] * phone[i]
            if abs(k.omega[i]) >= tuning.hysteresis { turning += 1 }
        }
        guard Double(turning) * k.dt >= tuning.bodyTurnRatioMinSeconds, sb > 1e-9 else { return nil }
        return (sp / sb).squareRoot()
    }

    /// Sprunghöhe aus der fusionierten senkrechten Bahn: höchster Punkt über dem Absprung (m).
    static func jumpHeight(_ run: FusedRun, landing: Date, airtime: Double) -> Double? {
        let end = landing.timeIntervalSince(run.startDate), start = end - airtime
        let inAir = run.samples.filter { $0.t >= start - 0.1 && $0.t <= end + 0.1 }
        guard let first = inAir.first, let top = inAir.map(\.up).max() else { return nil }
        return max(0, top - first.up)
    }

    // MARK: Signalverarbeitung

    /// Glättet und rechnet den Verlust zurück: S(x) + S(x − S(x)). Jede Glättung flacht die Spitze einer Kurve ab
    /// (Radius zu groß, Kurvenlage zu klein). Bleibt vom Signal der Anteil G, sind es so 1 − (1 − G)²: bei
    /// Schwungfrequenz fast 1, hohe Frequenzen (Rauschen, Pendeln) bleiben gedämpft.
    static func restored(_ x: [Double], smooth: ([Double]) -> [Double]) -> [Double] {
        let y = smooth(x)
        let rest = smooth(zip(x, y).map { $0 - $1 })
        return zip(y, rest).map { $0 + $1 }
    }

    /// Nullphasiger Tiefpass mit zurückgerechnetem Verlust.
    static func lowPass(_ x: [Double], cutoff: Double, dt: Double) -> [Double] {
        restored(x) { filtfilt($0, cutoff: cutoff, dt: dt) }
    }

    static func boxMean(_ x: [Double], half: Int) -> [Double] {
        var prefix = [0.0]
        prefix.reserveCapacity(x.count + 1)
        for v in x { prefix.append(prefix.last! + v) }
        return x.indices.map { i in
            let lo = max(0, i - half), hi = min(x.count, i + half + 1)
            return (prefix[hi] - prefix[lo]) / Double(hi - lo)
        }
    }

    static func derivative(_ x: [Double], dt: Double) -> [Double] {
        guard x.count > 2 else { return [Double](repeating: 0, count: x.count) }
        return x.indices.map { i in
            let a = max(0, i - 1), b = min(x.count - 1, i + 1)
            return (x[b] - x[a]) / (Double(b - a) * dt)
        }
    }

    /// Butterworth 2. Ordnung (bilinear), vor- und rückwärts: keine Phasenverschiebung.
    static func filtfilt(_ x: [Double], cutoff: Double, dt: Double) -> [Double] {
        guard x.count > 6, cutoff > 0, cutoff < 0.5 / dt else { return x }
        let k = tan(Double.pi * cutoff * dt)
        let q = 2.0.squareRoot()
        let norm = 1 / (1 + q * k + k * k)
        let b0 = k * k * norm, b1 = 2 * b0, b2 = b0
        let a1 = 2 * (k * k - 1) * norm, a2 = (1 - q * k + k * k) * norm
        func pass(_ y: [Double]) -> [Double] {
            var out = [Double](repeating: 0, count: y.count)
            var x1 = y[0], x2 = y[0], y1 = y[0], y2 = y[0]   // eingeschwungen am Anfangswert
            for i in y.indices {
                let v = b0 * y[i] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = y[i]; y2 = y1; y1 = v
                out[i] = v
            }
            return out
        }
        return Array(pass(Array(pass(x).reversed())).reversed())
    }
}
