import Foundation

/// Härtetest: macht aus einem Replay einen Tag mit schlechtem Empfang. Der Fehler wandert langsam wie bei echter Abschattung (tief in der
/// Jacke, Gondel, Wald) statt von Punkt zu Punkt zu springen, und das GPS meldet eine passend schlechte Genauigkeit.
/// Gleicher `seed`, gleicher Tag.
nonisolated struct PoorReception: Hashable, Sendable, Identifiable {
    /// Mittlerer Lagefehler, m (1 σ, beide Richtungen zusammen).
    var error: Double
    /// Gemeldete Genauigkeit, m; schwankt gleichmäßig zwischen beiden Werten.
    var reported: ClosedRange<Double>
    /// Fehler des Doppler-Tempos, m/s (1 σ).
    var speedError: Double
    /// So schnell vergisst der Fehler seinen Stand, s.
    var correlation: TimeInterval = 20

    var id: Self { self }

    var title: String {
        let low = Int(reported.lowerBound), high = Int(reported.upperBound)
        return low == high ? "\(low) m" : "\(low)–\(high) m"
    }

    static let levels = [
        PoorReception(error: 15, reported: 20...20, speedError: 0.6),
        PoorReception(error: 20, reported: 28...28, speedError: 1),
        PoorReception(error: 20, reported: 15...45, speedError: 1),
        PoorReception(error: 30, reported: 40...40, speedError: 1.5),
    ]

    func apply(to log: ReplayLog, seed: UInt64) -> ReplayLog {
        var log = log, random = Random(state: seed)
        var east = 0.0, north = 0.0, up = 0.0, last: Date?, count = 0
        for i in log.entries.indices {
            guard case .location(var r) = log.entries[i].event, r.horizontalAccuracy >= 0 else { continue }
            let keep = exp(-max(0, last.map { r.timestamp.timeIntervalSince($0) } ?? 1) / correlation)
            let fresh = error / 2.0.squareRoot() * (1 - keep * keep).squareRoot()
            last = r.timestamp
            east = east * keep + random.gauss() * fresh
            north = north * keep + random.gauss() * fresh
            up = up * keep + random.gauss() * fresh * 1.5   // Höhe ist beim GPS rund 1,5-mal so ungenau
            let middle = (reported.lowerBound + reported.upperBound) / 2
            let accuracy = middle + (reported.upperBound - middle) * sin(Double(count) / 40)
            count += 1
            r.coordinate = LocalProjection(origin: r.coordinate).unproject(east: east, north: north)
            r.horizontalAccuracy = max(r.horizontalAccuracy, accuracy)
            r.altitude = r.altitude.map { $0 + up }
            r.verticalAccuracy = r.verticalAccuracy.map { max($0, accuracy * 1.3) }
            if let speed = r.speed, speed >= 0 {
                r.speed = max(0, speed + random.gauss() * speedError)
                r.speedAccuracy = max(r.speedAccuracy ?? 0, speedError)
            }
            log.entries[i].event = .location(r)
        }
        return log
    }

    /// Wiederholbarer Zufall (SplitMix64).
    private struct Random: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func gauss() -> Double {
            let u = Double.random(in: 1e-12...1, using: &self), v = Double.random(in: 0...1, using: &self)
            return (-2 * Foundation.log(u)).squareRoot() * cos(2 * .pi * v)
        }
    }
}

extension ReplayCheck {
    /// Ergebnis einer Stufe über mehrere Durchläufe mit anderem Zufall.
    nonisolated struct Hardness: Hashable, Sendable, Identifiable {
        var level: PoorReception
        var outcomes: [Outcome]
        /// Durchläufe mit genau gleich vielen Abfahrten und Liftfahrten.
        var exact: Int
        /// Mittlere Abweichung (Anteil).
        var distance: Double
        var descent: Double

        var id: PoorReception { level }
    }

    /// Schwerster Fall: ohne Barometer. Verglichen wird mit den Sollwerten, bei eigenen Tagen mit der ungestörten Auswertung `normal`.
    nonisolated func hardness(_ log: ReplayLog, normal: Outcome, level: PoorReception, passes: Int = 3) -> Hardness {
        let e = log.header.expected
        let runs = e?.runs ?? normal.runs, lifts = e?.lifts ?? normal.lifts
        let distance = e?.distance ?? normal.distance, descent = e?.descent ?? normal.descent
        let outcomes = (0..<passes).map { run(level.apply(to: log, seed: UInt64($0 + 1)), usesBarometer: false) }
        func deviation(_ target: Double, _ value: (Outcome) -> Double) -> Double {
            target > 0 && !outcomes.isEmpty ? outcomes.map { abs(value($0) / target - 1) }.reduce(0, +) / Double(outcomes.count) : 0
        }
        return Hardness(level: level, outcomes: outcomes, exact: outcomes.count { $0.runs == runs && $0.lifts == lifts },
                        distance: deviation(distance) { $0.distance }, descent: deviation(descent) { $0.descent })
    }
}
