import Foundation

/// Hilfen zum Abspielen eines Tages: Punkt zu einer Uhrzeit, Abschnitt zu einem Punkt.
nonisolated enum DayTimeline {
    /// Index des letzten Punkts mit Zeitstempel ≤ `time` (binäre Suche); vor dem ersten Punkt 0.
    static func index(at time: Date, in points: [TrackPoint]) -> Int {
        guard !points.isEmpty else { return 0 }
        var lo = 0, hi = points.count - 1
        if time <= points[0].timestamp { return 0 }
        if time >= points[hi].timestamp { return hi }
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if points[mid].timestamp <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// Der Abschnitt, in dem ein Punkt liegt.
    static func segment(containing index: Int, in segments: [Segment]) -> Segment? {
        var lo = 0, hi = segments.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let s = segments[mid]
            if index < s.startIndex { hi = mid - 1 } else if index > s.endIndex { lo = mid + 1 } else { return s }
        }
        return nil
    }
}
