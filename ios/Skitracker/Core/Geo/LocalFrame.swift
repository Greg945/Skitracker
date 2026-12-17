import Foundation

/// Lokales Ost-Nord-Oben-System (ENU) an einem Ursprung, über WGS84 → ECEF → ENU (FUSION_PLAN 5.2).
/// Genau genug für eine Abfahrt (einige km), anders als die Kugel-Näherung in `GeoMath`.
nonisolated struct LocalFrame: Hashable, Codable, Sendable {
    var latitude: Double
    var longitude: Double
    var altitude: Double

    private static let a = 6_378_137.0
    private static let f = 1 / 298.257223563
    private static let e2 = f * (2 - f)

    init(latitude: Double, longitude: Double, altitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
    }

    static func ecef(latitude: Double, longitude: Double, altitude h: Double) -> (Double, Double, Double) {
        let la = latitude * .pi / 180, lo = longitude * .pi / 180
        let s = sin(la)
        let n = a / (1 - e2 * s * s).squareRoot()
        return ((n + h) * cos(la) * cos(lo), (n + h) * cos(la) * sin(lo), (n * (1 - e2) + h) * s)
    }

    /// (Ost, Nord, Oben) in Metern.
    func enu(latitude lat: Double, longitude lon: Double, altitude h: Double) -> (e: Double, n: Double, u: Double) {
        let o = Self.ecef(latitude: latitude, longitude: longitude, altitude: altitude)
        let p = Self.ecef(latitude: lat, longitude: lon, altitude: h)
        let dx = p.0 - o.0, dy = p.1 - o.1, dz = p.2 - o.2
        let la = latitude * .pi / 180, lo = longitude * .pi / 180
        let e = -sin(lo) * dx + cos(lo) * dy
        let n = -sin(la) * cos(lo) * dx - sin(la) * sin(lo) * dy + cos(la) * dz
        let u = cos(la) * cos(lo) * dx + cos(la) * sin(lo) * dy + sin(la) * dz
        return (e, n, u)
    }

    /// Zurück nach Breite, Länge (Grad) und Höhe (m).
    func geodetic(e: Double, n: Double, u: Double) -> (latitude: Double, longitude: Double, altitude: Double) {
        let la = latitude * .pi / 180, lo = longitude * .pi / 180
        let o = Self.ecef(latitude: latitude, longitude: longitude, altitude: altitude)
        let x = o.0 - sin(lo) * e - sin(la) * cos(lo) * n + cos(la) * cos(lo) * u
        let y = o.1 + cos(lo) * e - sin(la) * sin(lo) * n + cos(la) * sin(lo) * u
        let z = o.2 + cos(la) * n + sin(la) * u
        let lon = atan2(y, x)
        let p = (x * x + y * y).squareRoot()
        var lat = atan2(z, p * (1 - Self.e2))
        var h = 0.0
        for _ in 0..<5 {
            let s = sin(lat)
            let nn = Self.a / (1 - Self.e2 * s * s).squareRoot()
            h = p / cos(lat) - nn
            lat = atan2(z, p * (1 - Self.e2 * nn / (nn + h)))
        }
        return (lat * 180 / .pi, lon * 180 / .pi, h)
    }

    /// Normalschwere (Somigliana) mit Freiluft-Korrektur, m/s².
    static func normalGravity(latitude: Double, altitude: Double) -> Double {
        let s2 = pow(sin(latitude * .pi / 180), 2)
        let g0 = 9.7803253359 * (1 + 0.00193185265241 * s2) / (1 - 0.00669437999013 * s2).squareRoot()
        return g0 - 3.086e-6 * altitude
    }
}
