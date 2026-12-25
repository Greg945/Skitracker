import Foundation

/// Alle Sprünge eines Skitags, mit der Abfahrt, in der sie waren.
nonisolated struct DayJumps: Hashable, Sendable {
    struct Entry: Hashable, Sendable, Identifiable {
        /// Abfahrt, ab 0.
        var run: Int
        var jump: MotionTechnique.Jump
        var id: Int { jump.index }
    }

    /// Der Reihe nach.
    private(set) var entries: [Entry] = []

    var isEmpty: Bool { entries.isEmpty }
    var totalAirtime: Double { entries.reduce(0) { $0 + $1.jump.airtime } }

    init() {}

    /// Dieselbe Rechnung wie auf der Seite der Abfahrt, damit beide dasselbe zeigen.
    init(runs: [Segment], points: [TrackPoint], tuning: MotionTuning = .standard) {
        for (i, run) in runs.enumerated() {
            for jump in MotionTechnique.analyze(run, in: points, tuning: tuning)?.jumps ?? [] where entries.last?.jump.index != jump.index {
                entries.append(Entry(run: i, jump: jump))
            }
        }
    }

    /// Die längsten zuerst; bei gleicher Flugzeit der frühere.
    func longest(_ count: Int) -> [Entry] {
        Array(entries.sorted { ($1.jump.airtime, $0.jump.index) < ($0.jump.airtime, $1.jump.index) }.prefix(count))
    }
}
