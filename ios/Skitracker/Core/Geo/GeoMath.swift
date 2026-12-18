import Foundation

/// Geometrie-Hilfen auf der Kugel. Genau genug für Skigebiete (Fehler < 0,5 %).
nonisolated enum GeoMath {
    static let earthRadius: Double = 6_371_008.8

    /// Großkreis-Distanz in Metern (Haversine).
    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let lat1 = a.latitude.radians, lat2 = b.latitude.radians
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude).radians
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Anfangskurs von a nach b in Grad (0 = Nord, 90 = Ost).
    static func bearing(from a: GeoPoint, to b: GeoPoint) -> Double {
        let lat1 = a.latitude.radians, lat2 = b.latitude.radians
        let dLon = (b.longitude - a.longitude).radians
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x).degrees
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Punkt in `distance` Metern Entfernung in Richtung `bearing` (Grad, 0 = Nord). Eben genähert,
    /// genau genug für kurze Strecken (< 10 km).
    static func destination(from p: GeoPoint, bearing: Double, distance: Double) -> GeoPoint {
        let dNorth = distance * cos(bearing.radians), dEast = distance * sin(bearing.radians)
        return GeoPoint(latitude: p.latitude + (dNorth / earthRadius).degrees,
                        longitude: p.longitude + (dEast / (earthRadius * cos(p.latitude.radians))).degrees)
    }

    /// Länge eines Linienzugs in Metern.
    static func length(of points: [GeoPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }
}

/// Lokale ebene Projektion (Ost/Nord in Metern) um einen Bezugspunkt.
/// Schnell und für wenige Kilometer genau; Grundlage für Map-Matching (Phase 3).
nonisolated struct LocalProjection: Sendable {
    let origin: GeoPoint
    private let metersPerDegLat: Double
    private let metersPerDegLon: Double

    init(origin: GeoPoint) {
        self.origin = origin
        metersPerDegLat = GeoMath.earthRadius * .pi / 180
        metersPerDegLon = metersPerDegLat * cos(origin.latitude.radians)
    }

    func project(_ p: GeoPoint) -> (east: Double, north: Double) {
        ((p.longitude - origin.longitude) * metersPerDegLon,
         (p.latitude - origin.latitude) * metersPerDegLat)
    }

    func unproject(east: Double, north: Double) -> GeoPoint {
        GeoPoint(latitude: origin.latitude + north / metersPerDegLat,
                 longitude: origin.longitude + east / metersPerDegLon)
    }
}

nonisolated extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}
