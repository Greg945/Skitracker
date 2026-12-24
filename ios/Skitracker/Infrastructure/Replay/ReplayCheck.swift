import Foundation

/// Selbsttest: schickt ein Replay durch dieselbe Kette wie ein Skitag (Engine, Erkennung, Zuordnung) und vergleicht mit den Sollwerten.
/// Nichts wird gespeichert.
nonisolated struct ReplayCheck: Sendable {
    struct Outcome: Hashable, Sendable {
        var runs = 0
        var lifts = 0
        /// Abfahrten mit erkannter Piste.
        var matchedRuns = 0
        var distance = 0.0
        /// Alle Höhenmeter bergab, wie in den Sollwerten. Der Verlauf zeigt nur die der Abfahrten, ohne das Schieben zum Lift (rund 2 % weniger).
        var descent = 0.0
        var maxSpeed = 0.0
        var points = 0
        /// Verworfene GPS-Messungen.
        var rejected = 0
        /// Rechenzeit, s.
        var seconds = 0.0
    }

    struct Tuning: Sendable {
        /// Erlaubte Abweichung der Tagesstrecke.
        var distance = 0.03
        /// Erlaubte Abweichung der Höhenmeter bergab.
        var descent = 0.02
        /// Erlaubte Abweichung des Höchsttempos, m/s. Etwas zu niedrig ist normal: Es zählen drei Messungen in Folge.
        var maxSpeed = 1.5
    }

    var analyzer: DayAnalyzer
    var tuning = Tuning()

    func run(_ log: ReplayLog, usesBarometer: Bool) -> Outcome {
        let start = Date.now
        var settings = TrackingTuning.standard
        settings.vertical.usesBarometer = usesBarometer
        var engine = TrackingEngine(tuning: settings)
        var points: [TrackPoint] = []
        for entry in log.entries {
            if let p = engine.process(entry.event) { points.append(p) }
        }
        let result = analyzer.analyze(points)
        let summary = DaySummary(segments: result.segments)
        return Outcome(runs: summary.runs.count, lifts: summary.lifts.count,
                       matchedRuns: summary.runs.count { $0.primaryKey != nil },
                       distance: engine.metrics.distance, descent: result.correctedElevation?.descent ?? engine.metrics.descent,
                       maxSpeed: engine.metrics.maxSpeed, points: points.count, rejected: engine.metrics.rejectedCount,
                       seconds: Date.now.timeIntervalSince(start))
    }

    /// Was nicht zu den Sollwerten passt; leer = alles gut.
    func problems(_ o: Outcome, expected e: ReplayLog.Expected) -> [String] {
        var list: [String] = []
        if o.runs != e.runs { list.append(String(localized: "\(o.runs) statt \(e.runs) Abfahrten")) }
        if o.lifts != e.lifts { list.append(String(localized: "\(o.lifts) statt \(e.lifts) Liftfahrten")) }
        if e.distance > 0, abs(o.distance / e.distance - 1) > tuning.distance {
            list.append(String(localized: "Strecke \(Self.percent(o.distance / e.distance - 1))"))
        }
        if e.descent > 0, abs(o.descent / e.descent - 1) > tuning.descent {
            list.append(String(localized: "Höhenmeter \(Self.percent(o.descent / e.descent - 1))"))
        }
        if abs(o.maxSpeed - e.maxSpeed) > tuning.maxSpeed {
            list.append(String(localized: "Höchsttempo \(Int((o.maxSpeed * 3.6).rounded())) statt \(Int((e.maxSpeed * 3.6).rounded())) km/h"))
        }
        return list
    }

    static func percent(_ v: Double) -> String {
        v.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()).locale(Locale(identifier: "de_AT")))
    }
}
