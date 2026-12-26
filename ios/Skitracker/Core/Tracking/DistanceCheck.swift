import Foundation

/// Vergleicht die Strecke aus dem Tempo alle `window` s mit der Luftlinie. Manche GPS-Chips melden langsames Tempo dauerhaft zu
/// niedrig (Skateboard-Test am Redmi, 26.12.2026: rund 15 %). Kürzer als die Luftlinie kann der Weg aber nie sein. Was über die
/// Ungenauigkeit der beiden Orte hinaus fehlt, kommt dazu. Bei richtigem Tempo ändert das fast nichts: Abfahrten haben Kurven, dort
/// ist die Luftlinie ohnehin kürzer.
nonisolated struct DistanceCheck: Codable, Hashable, Sendable {
    /// Kürzer überwiegt das Zittern der Orte, länger verschwinden die Fehler in den Kurven, s.
    static let window: TimeInterval = 30
    static let accuracyFactor = 0.75
    /// Höchstens so viel der gefahrenen Strecke kommt dazu; im Stand (Ort wandert) also nichts.
    static let maxShare = 0.5

    private struct Anchor: Codable, Hashable, Sendable {
        var time: Date
        var coordinate: GeoPoint
        var accuracy: Double
    }

    private var anchor: Anchor?
    private var driven = 0.0

    init() {}

    /// Beginnt neu, z. B. nach einem Funkloch oder einem Ortssprung.
    mutating func reset() {
        anchor = nil
        driven = 0
    }

    /// Neuer Punkt, `step` m nach dem letzten. Gibt zurück, wie viele Meter bisher fehlen.
    mutating func add(time: Date, coordinate: GeoPoint, accuracy: Double, step: Double) -> Double {
        guard let from = anchor, accuracy >= 0 else {
            if accuracy >= 0 { restart(time, coordinate, accuracy) }
            return 0
        }
        driven += step
        guard time.timeIntervalSince(from.time) >= Self.window else { return 0 }
        let certain = GeoMath.distance(from.coordinate, coordinate) - Self.accuracyFactor * hypot(from.accuracy, accuracy)
        let missing = min(max(certain - driven, 0), driven * Self.maxShare)
        restart(time, coordinate, accuracy)
        return missing
    }

    private mutating func restart(_ time: Date, _ coordinate: GeoPoint, _ accuracy: Double) {
        anchor = Anchor(time: time, coordinate: coordinate, accuracy: accuracy)
        driven = 0
    }
}
