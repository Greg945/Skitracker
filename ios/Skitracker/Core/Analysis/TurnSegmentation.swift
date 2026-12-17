import Foundation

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
    /// Kurvenlage atan(v·ω/g), Spitze und Mittel (Grad, Betrag)
    var peakLean: Double
    var meanLean: Double
    /// Gegenprobe aus der Querkraft der Bahn atan(a_quer / (g + a_oben)), Spitze, Grad
    var forceLean: Double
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
        guard s.count > 20 else { return empty }
        let n = s.count
        let dt = (s[n - 1].t - s[0].t) / Double(n - 1)
        guard dt > 0 else { return empty }
        let g = LocalFrame.normalGravity(latitude: run.frame.latitude, altitude: run.frame.altitude)

        // 1. Geschwindigkeitsvektor mitteln (Pendeln des Rumpfs heraus), Beschleunigung daraus
        let half = max(1, Int((tuning.velocityWindow / dt / 2).rounded()))
        let vE = boxMean(s.map(\.vEast), half: half), vN = boxMean(s.map(\.vNorth), half: half)
        let vU = boxMean(s.map(\.vUp), half: half)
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
        omega = filtfilt(omega, cutoff: tuning.lowPassHz, dt: dt)
        aLat = filtfilt(aLat, cutoff: tuning.lowPassHz, dt: dt)
        let aUp = filtfilt(aU, cutoff: tuning.lowPassHz, dt: dt)
        var lean = [Double](repeating: 0, count: n)
        for i in 0..<n where speed[i] >= tuning.minSpeed {
            lean[i] = atan(speed[i] * omega[i] / g) * 180 / .pi
        }

        // 3. Grenzen = Nulldurchgänge mit Hysterese
        var bounds: [Int] = []
        var side = 0
        var lastZero = 0
        for i in 1..<n {
            if (omega[i - 1] > 0) != (omega[i] > 0) { lastZero = i }
            let moving = speed[i] >= tuning.minSpeed
            if moving, omega[i] > tuning.hysteresis, side != 1 {
                if side != 0 { bounds.append(lastZero) } else { bounds.append(lastZero) }
                side = 1
            } else if moving, omega[i] < -tuning.hysteresis, side != -1 {
                bounds.append(lastZero)
                side = -1
            } else if !moving, side != 0 {
                bounds.append(i)
                side = 0
            }
        }
        if side != 0 { bounds.append(n - 1) }
        // Paare bilden: jeder Schwung von einer Grenze zur nächsten, solange sich die Seite gehalten hat
        var ranges: [(Int, Int)] = []
        for (a, b) in zip(bounds, bounds.dropFirst()) where b > a { ranges.append((a, b)) }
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
            let peak = abs(lean[peakIdx])
            guard peak >= tuning.minLean else { continue }
            let direction: Turn.Direction = lean[peakIdx] >= 0 ? .left : .right
            // Radius im Scheitel: Median von v/|ω| über ±0,1 s um die stärkste Kurvenlage
            let w = max(1, Int((0.1 / dt).rounded()))
            let middle = max(a, peakIdx - w)...min(b, peakIdx + w)
            let radii = middle.compactMap { i -> Double? in
                abs(omega[i]) > 1e-3 && speed[i] >= tuning.minSpeed ? speed[i] / abs(omega[i]) : nil
            }
            let allRadii = seg.compactMap { i -> Double? in
                abs(omega[i]) > 0.05 && speed[i] >= tuning.minSpeed ? speed[i] / abs(omega[i]) : nil
            }
            var distance = 0.0
            for i in (a + 1)...b { distance += speed[i] * dt }
            let forceLean = seg.map { abs(atan2(aLat[$0], g + aUp[$0])) * 180 / .pi }.max() ?? 0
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
                radius: radii.isEmpty ? (allRadii.min() ?? 0) : TurnReport.median(radii),
                minRadius: allRadii.min() ?? 0,
                peakLean: peak, meanLean: seg.map { abs(lean[$0]) }.reduce(0, +) / Double(seg.count),
                forceLean: forceLean, uncertain: abs(forceLean - peak) > tuning.crossCheckLean,
                peakG: peakG, speedIn: speed[a], speedOut: speed[b],
                edgeChange: Double(hi - lo) * dt, unloading: unloading,
                slope: distance > 1 ? atan(max(loss, 0) / distance) * 180 / .pi : 0,
                terrainSlope: terrain.flatMap { model in
                    let c = run.coordinate(of: s[peakIdx])
                    return model.slope(latitude: c.latitude, longitude: c.longitude)?.degrees
                }))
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

    /// Sprunghöhe aus der fusionierten senkrechten Bahn: höchster Punkt über dem Absprung (m).
    static func jumpHeight(_ run: FusedRun, landing: Date, airtime: Double) -> Double? {
        let end = landing.timeIntervalSince(run.startDate), start = end - airtime
        let inAir = run.samples.filter { $0.t >= start - 0.1 && $0.t <= end + 0.1 }
        guard let first = inAir.first, let top = inAir.map(\.up).max() else { return nil }
        return max(0, top - first.up)
    }

    // MARK: Signalverarbeitung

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
