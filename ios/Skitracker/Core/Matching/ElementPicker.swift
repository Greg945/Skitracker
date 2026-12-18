import Foundation

/// Was auf der Karte angetippt wurde.
nonisolated enum MapSelection: Identifiable, Hashable, Sendable {
    case piste(Piste)
    case lift(Lift)

    var id: String {
        switch self {
        case .piste(let p): "p" + p.id
        case .lift(let l): "l" + l.id
        }
    }
}

/// Findet die Piste oder den Lift an einer angetippten Stelle. Rechnet selbst mit der Geometrie
/// des Skigebiets, unabhängig davon, was der Kartenrenderer gerade zeichnet (MapLibre und die
/// vereinfachte Karte nutzen dieselbe Logik).
nonisolated struct ElementPicker: Sendable {
    private let lifts: [Lift]
    private let pistes: [Piste]
    private let liftIndex: SpatialIndex
    private let pisteIndex: SpatialIndex

    init(resort: Resort) {
        lifts = resort.lifts.filter { $0.line.count >= 2 }
        // Pistenflächen haben einen Umriss statt einer Linie; die Piste selbst ist als Linie da.
        pistes = resort.pistes.filter { !$0.isArea && $0.line.count >= 2 }
        liftIndex = SpatialIndex(lines: lifts.map(\.line), cellSize: 100)
        pisteIndex = SpatialIndex(lines: pistes.map(\.line), cellSize: 100)
    }

    /// Nächstes Element innerhalb `radius` Metern. Lifte kreuzen oft Pisten; ein Lift gewinnt,
    /// solange er nicht deutlich weiter weg ist (Liftlinien sind dünner und schwerer zu treffen).
    func pick(at point: GeoPoint, radius: Double) -> MapSelection? {
        let lift = liftIndex.query(point, radius: radius).min { $0.distance < $1.distance }
        let piste = pisteIndex.query(point, radius: radius).min { $0.distance < $1.distance }
        switch (lift, piste) {
        case let (l?, p?):
            return l.distance <= p.distance * 1.5 + radius * 0.1 ? .lift(lifts[l.line]) : .piste(pistes[p.line])
        case let (l?, nil): return .lift(lifts[l.line])
        case let (nil, p?): return .piste(pistes[p.line])
        case (nil, nil): return nil
        }
    }
}
