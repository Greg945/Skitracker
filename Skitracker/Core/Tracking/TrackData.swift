import Foundation

/// Punkte und ausgewertete Abschnitte eines Tages, direkt übergeben statt aus dem Speicher geladen
/// (z. B. die laufende Aufnahme, die erst beim Beenden fertig gespeichert wird).
nonisolated struct TrackData: Sendable {
    var points: [TrackPoint]
    var segments: [Segment]
    var resortID: String?
    /// Wann ausgewertet wurde (Uhrzeit des letzten Punkts).
    var asOf: Date? { points.last?.timestamp }
}
