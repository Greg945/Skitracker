import Foundation

/// Hütten und WCs als Schildchen auf der Karte: wo sie stehen, wie groß sie sind und welches angetippt wurde.
/// Beide Karten (MapLibre und die vereinfachte) nutzen dieselben Maße.
nonisolated struct PlacePins: Equatable, Sendable {
    struct Pin: Equatable, Sendable {
        var place: ResortPlace
        /// WC in oder neben einer Hütte: Schildchen rechts daneben, sonst lägen beide übereinander.
        var isBeside: Bool
    }

    let pins: [Pin]

    /// Durchmesser bei voller Größe, pt.
    static let diameter = 28.0
    /// Versatz nach rechts bei `isBeside`, pt bei voller Größe.
    static let sideOffset = 30.0
    /// Bis zu diesem Abstand gehört ein WC zur Hütte, m.
    static let sideDistance = 100.0
    /// Zugabe rund um das Schildchen beim Antippen, pt.
    static let tapMargin = 8.0
    /// Weiter herausgezoomt sind sie weg, sonst liegt das ganze Gebiet darunter.
    static let minimumZoom = 9.5
    /// Kleine Schildchen in der Übersicht, volle Größe ab `fullZoom`.
    static let small = (zoom: 10.0, scale: 0.6)
    static let fullZoom = 13.0

    init(_ places: [ResortPlace]) {
        let huts = places.filter { $0.kind == .hut }
        pins = places.map { place in
            Pin(place: place, isBeside: place.kind == .toilet && huts.contains { GeoMath.distance($0.point, place.point) < Self.sideDistance })
        }
    }

    static func scale(atZoom zoom: Double) -> Double {
        let t = min(max((zoom - small.zoom) / (fullZoom - small.zoom), 0), 1)
        return small.scale + (1 - small.scale) * t
    }

    /// Mitte des Schildchens auf dem Bildschirm; `point` ist der Ort dort.
    static func center(_ pin: Pin, at point: CGPoint, scale: Double) -> CGPoint {
        CGPoint(x: point.x + (pin.isBeside ? sideOffset * scale : 0), y: point.y)
    }

    /// Das angetippte Schildchen, bei mehreren das nächste.
    func pick(at tap: CGPoint, scale: Double, toScreen: (GeoPoint) -> CGPoint) -> ResortPlace? {
        pins.map { pin -> (place: ResortPlace, distance: Double) in
            let c = Self.center(pin, at: toScreen(pin.place.point), scale: scale)
            return (pin.place, hypot(c.x - tap.x, c.y - tap.y))
        }
        .filter { $0.distance <= Self.diameter / 2 * scale + Self.tapMargin }
        .min { $0.distance < $1.distance }?.place
    }
}

/// Was neben einer Hütte oder einem WC liegt, damit man den Ort im Gebiet einordnen kann.
nonisolated struct PlaceSurroundings: Equatable, Sendable {
    /// Nächste Piste mit Nummer.
    var piste: Piste?
    /// Nächster Lift (Tal- oder Bergstation).
    var lift: Lift?

    static let pisteRadius = 200.0
    static let stationRadius = 400.0

    init(of place: ResortPlace, resort: Resort) {
        let numbered = resort.pistes.filter { !$0.isArea && $0.line.count >= 2 && $0.ref?.isEmpty == false }
        piste = SpatialIndex(lines: numbered.map(\.line), cellSize: 100).query(place.point, radius: Self.pisteRadius)
            .min { $0.distance < $1.distance }.map { numbered[$0.line] }
        lift = resort.lifts.filter { $0.kind != .magicCarpet }
            .compactMap { lift -> (Lift, Double)? in
                guard let a = lift.line.first, let b = lift.line.last else { return nil }
                return (lift, min(GeoMath.distance(a, place.point), GeoMath.distance(b, place.point)))
            }
            .filter { $0.1 < Self.stationRadius }.min { $0.1 < $1.1 }?.0
    }
}
