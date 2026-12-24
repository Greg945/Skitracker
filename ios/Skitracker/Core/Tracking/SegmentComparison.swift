import Foundation

/// Was sich an Abfahrten und Liftfahrten zwischen zwei Auswertungen desselben Tages ändert.
nonisolated struct SegmentComparison: Equatable, Sendable {
    struct Change: Identifiable, Hashable, Sendable {
        enum Kind: Hashable, Sendable { case added, removed }
        var id: String { "\(kind)-\(segment.start.timeIntervalSinceReferenceDate)" }
        var kind: Kind
        var segment: Segment
    }

    /// Nach Uhrzeit.
    var changes: [Change]

    /// Eine Fahrt gilt als dieselbe, wenn sie sich mit einer der gleichen Art mindestens zur Hälfte der längeren deckt.
    /// Zerfällt eine Abfahrt in zwei gleich lange, sind das deshalb eine weniger und zwei mehr.
    init(from old: [Segment], to new: [Segment], minOverlap: Double = 0.5) {
        func rides(_ list: [Segment]) -> [Segment] { list.filter { $0.kind == .run || $0.kind == .lift } }
        func isIn(_ s: Segment, _ list: [Segment]) -> Bool {
            list.contains { o in
                guard o.kind == s.kind else { return false }
                let shared = min(o.end, s.end).timeIntervalSince(max(o.start, s.start))
                return shared > minOverlap * max(o.duration, s.duration)
            }
        }
        let a = rides(old), b = rides(new)
        changes = (a.filter { !isIn($0, b) }.map { Change(kind: .removed, segment: $0) }
            + b.filter { !isIn($0, a) }.map { Change(kind: .added, segment: $0) })
            .sorted { $0.segment.start < $1.segment.start }
    }
}
