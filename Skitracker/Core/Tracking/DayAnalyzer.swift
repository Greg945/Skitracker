import Foundation

/// Wertet die Punkte eines Tages aus: Abschnitte erkennen, dann Pisten und Lifte zuordnen.
/// Rein und deterministisch; das Ergebnis wird am Tag zwischengespeichert.
nonisolated struct DayAnalyzer: Sendable {
    /// Bei Änderungen an Erkennung, Zuordnung oder Skigebietsdaten erhöhen: alle Tage werden neu
    /// ausgewertet (die Punkte bleiben unverändert).
    static let version = 4

    var tuning: SegmentTuning = .standard
    /// Liefert das Skigebiet zu den Punkten (oder nil, dann ohne Zuordnung).
    var resortFor: @Sendable ([TrackPoint]) -> Resort? = { _ in nil }

    struct Result: Sendable {
        var segments: [Segment]
        var resortID: String?
    }

    func analyze(_ points: [TrackPoint]) -> Result {
        var segments = SegmentDetector.detect(points, tuning: tuning)
        guard let resort = resortFor(points) else { return Result(segments: segments) }
        let pistes = MapMatcher.pistes(of: resort)
        let lifts = MapMatcher.lifts(of: resort)
        for i in segments.indices {
            let range = segments[i].startIndex...segments[i].endIndex
            switch segments[i].kind {
            case .run: segments[i].matches = pistes.match(points, range: range)
            case .lift: segments[i].matches = lifts.match(points, range: range)
            default: break
            }
            // Zeit und Tempo je Teil, für Bestwerte pro Piste
            segments[i].matches = segments[i].matches?.map { m in
                var m = m
                let lo = max(m.startIndex, 0), hi = min(m.endIndex, points.count - 1)
                guard hi >= lo else { return m }
                m.duration = points[hi].timestamp.timeIntervalSince(points[lo].timestamp)
                m.maxSpeed = hi - lo >= 2
                    ? (lo + 1...hi - 1).map { min(points[$0 - 1].speed, points[$0].speed, points[$0 + 1].speed) }.max()
                    : points[lo...hi].map(\.speed).max()
                return m
            }
        }
        return Result(segments: segments, resortID: resort.id)
    }
}
