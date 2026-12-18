import Foundation

/// Ein Abschnitt des Skitags (Abfahrt, Liftfahrt, Pause, …) mit eigener Statistik.
/// Wird von `SegmentDetector` aus den gespeicherten Trackpunkten berechnet.
nonisolated struct Segment: Codable, Hashable, Sendable, Identifiable {
    var kind: SegmentKind
    var start: Date
    var end: Date
    /// Index des ersten und letzten Punkts (inklusive) im Punkt-Array des Tages.
    var startIndex: Int
    var endIndex: Int
    /// Strecke in m.
    var distance: Double = 0
    var ascent: Double = 0
    var descent: Double = 0
    /// Höchstgeschwindigkeit in m/s (über 3 Punkte gehalten, wie in der Engine).
    var maxSpeed: Double = 0
    var startAltitude: Double = 0
    var endAltitude: Double = 0
    /// Pisten (Abfahrt) bzw. Lift (Liftfahrt) in zeitlicher Reihenfolge; `nil` ohne Skigebietsdaten.
    var matches: [ElementMatch]?

    /// Hauptpiste bzw. Lift: der längste zugeordnete Teil.
    var primaryKey: String? {
        matches?.filter { $0.key != nil }.max { $0.distance < $1.distance }?.key
    }

    var id: Date { start }
    var duration: TimeInterval { end.timeIntervalSince(start) }
    /// Durchschnitt über die ganze Dauer, m/s.
    var averageSpeed: Double { duration > 0 ? distance / duration : 0 }
    var pointCount: Int { endIndex - startIndex + 1 }
}

/// Kennzahlen eines Tages, abgeleitet aus seinen Abschnitten.
nonisolated struct DaySummary: Hashable, Sendable {
    var runs: [Segment] = []
    var lifts: [Segment] = []
    var time: [SegmentKind: TimeInterval] = [:]
    var runDistance: Double = 0

    init(segments: [Segment]) {
        for s in segments {
            time[s.kind, default: 0] += s.duration
            switch s.kind {
            case .run: runs.append(s); runDistance += s.distance
            case .lift: lifts.append(s)
            default: break
            }
        }
    }

    func time(_ kind: SegmentKind) -> TimeInterval { time[kind] ?? 0 }

    /// Wie oft jede Piste gefahren wurde (eine Abfahrt zählt je Piste höchstens einmal).
    var pisteCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for run in runs {
            for key in Set((run.matches ?? []).compactMap(\.key)) { counts[key, default: 0] += 1 }
        }
        return counts
    }

    /// Wie oft jeder Lift genommen wurde.
    var liftCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for lift in lifts {
            if let key = lift.primaryKey { counts[key, default: 0] += 1 }
        }
        return counts
    }
    var longestRun: Segment? { runs.max { $0.distance < $1.distance } }
    var fastestRun: Segment? { runs.max { $0.maxSpeed < $1.maxSpeed } }

    /// Wartezeit (Anstehen) direkt vor einer Liftfahrt.
    static func waitBefore(_ lift: Segment, in segments: [Segment]) -> TimeInterval? {
        guard let i = segments.firstIndex(of: lift), i > 0, segments[i - 1].kind == .queue else { return nil }
        return segments[i - 1].duration
    }
}
