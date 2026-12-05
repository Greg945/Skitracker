import Foundation

/// Wertet die Punkte eines Tages aus: Abschnitte erkennen, dann Pisten und Lifte zuordnen.
/// Rein und deterministisch; das Ergebnis wird am Tag zwischengespeichert.
nonisolated struct DayAnalyzer: Sendable {
    /// Bei Änderungen an Erkennung, Zuordnung oder Skigebietsdaten erhöhen: alle Tage werden neu
    /// ausgewertet (die Punkte bleiben unverändert).
    static let version = 2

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
        }
        return Result(segments: segments, resortID: resort.id)
    }
}
