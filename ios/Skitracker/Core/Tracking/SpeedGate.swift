import Foundation

/// Prüft das Doppler-Tempo auf Sprünge, die beim Skifahren nicht möglich sind (Reflexionen an Felswänden, Neustart
/// des Empfangs). `LocationFilter` prüft nur Positionen; das Tempo kann trotzdem falsch sein, und das iPhone meldet
/// dabei oft eine gute Genauigkeit.
///
/// Erlaubt ist, was Beschleunigung und Messfehler seit dem letzten gültigen Wert zulassen. Was darüber liegt, zählt
/// erst, wenn mehrere Messungen hintereinander zueinander passen: Dann war der alte Wert falsch.
nonisolated struct SpeedGate: Codable, Hashable, Sendable {
    struct Sample: Codable, Hashable, Sendable {
        var time: Date
        var speed: Double
        var accuracy: Double
    }

    private var last: Sample?
    private var candidate: Sample?
    private var candidateCount = 0
    private(set) var rejectedCount = 0

    mutating func accepts(_ s: Sample, tuning: TrackingTuning) -> Bool {
        guard let last, s.time.timeIntervalSince(last.time) <= tuning.maxSpeedCheckGap else { return accept(s) }
        if Self.isPossible(from: last, to: s, tuning: tuning) { return accept(s) }
        candidateCount = candidate.map { Self.isPossible(from: $0, to: s, tuning: tuning) } == true ? candidateCount + 1 : 1
        candidate = s
        if candidateCount >= tuning.speedOutlierConfirmations { return accept(s) }
        rejectedCount += 1
        return false
    }

    private mutating func accept(_ s: Sample) -> Bool {
        last = s
        candidate = nil
        candidateCount = 0
        return true
    }

    /// Ob man in der Zeit dazwischen so viel schneller oder langsamer werden kann.
    static func isPossible(from a: Sample, to b: Sample, tuning: TrackingTuning) -> Bool {
        let dt = b.time.timeIntervalSince(a.time)
        guard dt > 0 else { return false }
        let noise = 3 * hypot(max(a.accuracy, 0.3), max(b.accuracy, 0.3))
        let change = b.speed - a.speed
        return change <= tuning.maxAcceleration * dt + noise && -change <= tuning.maxDeceleration * dt + noise
    }
}
