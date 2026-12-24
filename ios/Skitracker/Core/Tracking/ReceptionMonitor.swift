import Foundation

/// Merkt anhaltend schlechten GPS-Empfang während der Fahrt. Einzelne schlechte Orte und Lifte (dort drosselt die Akku-Steuerung das GPS
/// absichtlich) zählen nicht.
nonisolated struct ReceptionMonitor: Sendable {
    struct Tuning: Sendable {
        /// Ab dieser mittleren Genauigkeit ist der Empfang schlecht, m; wieder gut erst unter dem zweiten Wert.
        var poor = 25.0
        var recovered = 18.0
        /// Zeitkonstante des Mittels, s Fahrt.
        var window: TimeInterval = 90
        /// So viel Fahrt braucht das erste Urteil, s.
        var minObserved: TimeInterval = 90
        /// Längere Abstände zwischen zwei Orten zählen nur so lang, s.
        var maxStep: TimeInterval = 5
        /// Ein Ort zählt höchstens als so ungenau, m, sonst beherrscht ein einziger das Mittel. Gilt auch für ungültige.
        var limit = 80.0
    }

    var tuning = Tuning()
    private var mean: Double?
    private var observed: TimeInterval = 0
    private var last: Date?
    /// Mittlere Genauigkeit in m, solange der Empfang schlecht ist; sonst nil.
    private(set) var poorAccuracy: Double?

    init(tuning: Tuning = Tuning()) { self.tuning = tuning }

    mutating func add(accuracy: Double, at time: Date, isRiding: Bool) {
        guard isRiding else { last = nil; return }
        defer { last = time }
        guard let last, time > last else { return }
        let step = min(time.timeIntervalSince(last), tuning.maxStep)
        let value = accuracy < 0 ? tuning.limit : min(accuracy, tuning.limit)
        let old = mean ?? value
        let new = old + (1 - exp(-step / tuning.window)) * (value - old)
        mean = new
        observed += step
        guard observed >= tuning.minObserved else { return }
        poorAccuracy = new >= (poorAccuracy == nil ? tuning.poor : tuning.recovered) ? new : nil
    }
}
