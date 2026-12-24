import Foundation

/// Eine Abfahrt gegen deine anderen Fahrten auf derselben Piste: schnellste, Abstand zur Bestzeit, Platz.
///
/// Verglichen wird nur, was vergleichbar ist: dieselbe Piste und fast dieselbe Strecke darauf. Wer oben später
/// einsteigt oder unten früher abbiegt, bekommt sonst eine Bestzeit geschenkt.
nonisolated struct PisteComparison: Hashable, Sendable {
    /// So weit darf die Strecke auf der Piste abweichen.
    static let distanceTolerance = 0.12
    /// Kürzere Stücke sind zu ungenau für einen Vergleich, m.
    static let minDistance = 300.0

    /// `Piste.groupKey`
    let key: String
    /// Zeit auf der Piste, s.
    let duration: TimeInterval
    /// Beste andere Fahrt.
    let bestOther: TimeInterval
    let bestOtherDate: Date
    /// Die ganze Abfahrt dazu und ihr Tag, für den Vergleich Meter für Meter (`RunDuel`).
    let bestOtherSegment: Segment
    let bestOtherDay: UUID
    /// 1 = schnellste.
    let rank: Int
    /// Vergleichbare Fahrten, diese mitgezählt.
    let count: Int

    /// Rückstand auf die beste andere Fahrt, s; negativ = schneller.
    var gap: TimeInterval { duration - bestOther }
    var isBest: Bool { rank == 1 }

    /// nil, wenn es keine zweite vergleichbare Fahrt gibt.
    init?(run: Segment, days: [RecordBook.DayInput]) {
        guard run.kind == .run, let key = run.primaryKey, key.hasPrefix("piste:") else { return nil }
        let rides = ElementStats(key: key, days: days).rides
        guard let this = rides.first(where: { $0.start == run.start }), this.duration > 0, this.distance >= Self.minDistance else { return nil }
        let others = rides.filter {
            $0.start != run.start && $0.duration > 0 && abs($0.distance - this.distance) <= Self.distanceTolerance * this.distance
        }
        guard let best = others.min(by: { $0.duration < $1.duration }) else { return nil }
        self.key = key
        duration = this.duration
        bestOther = best.duration
        bestOtherDate = best.start
        bestOtherSegment = best.segment
        bestOtherDay = best.dayID
        rank = 1 + others.count { $0.duration < this.duration }
        count = others.count + 1
    }
}
