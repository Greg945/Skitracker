import Foundation

/// Passpunkte eines Pistenplans: Wo liegt ein bekannter Ort (Liftstation) auf dem Bild?
/// Daten, kein Code: `Resources/Resorts/<id>/<id>.pistenplan.json`.
nonisolated struct PlanGeoreference: Codable, Hashable, Sendable {
    struct ControlPoint: Codable, Hashable, Sendable {
        var name: String
        var lon: Double
        var lat: Double
        /// Bildpunkt (Pixel im Originalbild, Ursprung oben links).
        var x: Double
        var y: Double
    }

    /// Größe des Originalbilds in Pixeln.
    var width: Double
    var height: Double
    var points: [ControlPoint]
    /// Aufgemalte Pistennummern. Zwischen den Passpunkten weicht das Panorama bis ~100 px von den echten
    /// Linien ab, deshalb hängen Sonne und Antippen an den Nummern statt an umgerechneten Pistenlinien.
    var labels: [Label]?

    struct Label: Codable, Hashable, Sendable {
        /// Pistennummer wie in den Pistendaten („14a“).
        var ref: String
        /// Mitte der Nummer im Originalbild.
        var x: Double
        var y: Double

        var groupKey: String { "piste:\(ref)" }
    }

    /// Nächste Pistennummer innerhalb von `radius` Pixeln des Originalbilds.
    func label(atX x: Double, y: Double, radius: Double) -> Label? {
        func distance(_ l: Label) -> Double { ((l.x - x) * (l.x - x) + (l.y - y) * (l.y - y)).squareRoot() }
        return labels?.filter { distance($0) <= radius }.min { distance($0) < distance($1) }
    }
}

/// Bildet Orte auf ein gemaltes Panorama ab (Pistenplan). Ein Panorama hat keine feste
/// Projektion, deshalb eine Thin-Plate-Spline durch die Passpunkte: exakt an den Liftstationen,
/// glatt dazwischen. Kreuzvalidiert (je ein Passpunkt weggelassen) liegt der Fehler bei Ischgl im
/// Mittel bei ~40 px von 5000 px Bildbreite.
nonisolated struct PlanProjection: Sendable {
    let georeference: PlanGeoreference
    private let centers: [(Double, Double)]
    private let weightsX: [Double]
    private let weightsY: [Double]
    private let origin: GeoPoint

    init?(georeference: PlanGeoreference) {
        let pts = georeference.points
        guard pts.count >= 3 else { return nil }
        self.georeference = georeference
        let count = Double(pts.count)
        let lat: Double = pts.reduce(0) { $0 + $1.lat } / count
        let lon: Double = pts.reduce(0) { $0 + $1.lon } / count
        origin = GeoPoint(latitude: lat, longitude: lon)
        let o = origin
        centers = pts.map { Self.local(GeoPoint(latitude: $0.lat, longitude: $0.lon), origin: o) }

        // Gleichungssystem [K P; Pᵀ 0] · [w; a] = [v; 0]
        let n = pts.count, size = n + 3
        var a = [[Double]](repeating: [Double](repeating: 0, count: size), count: size)
        for i in 0..<n {
            for j in 0..<n { a[i][j] = Self.kernel(Self.distance(centers[i], centers[j])) }
            let poly = [1, centers[i].0, centers[i].1]
            for k in 0..<3 { a[i][n + k] = poly[k]; a[n + k][i] = poly[k] }
        }
        guard let wx = Self.solve(a, pts.map(\.x) + [0, 0, 0]),
              let wy = Self.solve(a, pts.map(\.y) + [0, 0, 0]) else { return nil }
        weightsX = wx
        weightsY = wy
    }

    /// Bildpunkt (Pixel im Originalbild) eines Ortes.
    func imagePoint(_ p: GeoPoint) -> (x: Double, y: Double) {
        let c = Self.local(p, origin: origin)
        let n = centers.count
        var x = weightsX[n] + weightsX[n + 1] * c.0 + weightsX[n + 2] * c.1
        var y = weightsY[n] + weightsY[n + 1] * c.0 + weightsY[n + 2] * c.1
        for i in 0..<n {
            let k = Self.kernel(Self.distance(c, centers[i]))
            x += weightsX[i] * k
            y += weightsY[i] * k
        }
        return (x, y)
    }

    /// Richtung auf dem Bild (Grad, 0 = nach oben, im Uhrzeigersinn) für eine Himmelsrichtung
    /// (Grad, 0 = Nord) an einem Ort. Das Panorama ist verzerrt, deshalb je Ort neu berechnet.
    func imageAngle(heading: Double, at p: GeoPoint, step: Double = 40) -> Double {
        let a = imagePoint(p)
        let b = imagePoint(GeoMath.destination(from: p, bearing: heading, distance: step))
        let angle = atan2(b.x - a.x, -(b.y - a.y)) * 180 / .pi
        return (angle + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Liegt der Ort im Gebiet der Passpunkte (mit Rand)? Weit draußen ist die Abbildung sinnlos.
    func covers(_ p: GeoPoint, margin: Double = 1500) -> Bool {
        let lats = georeference.points.map(\.lat), lons = georeference.points.map(\.lon)
        let dLat = margin / 111_000
        let dLon = margin / (111_000 * cos(p.latitude * .pi / 180))
        return p.latitude >= lats.min()! - dLat && p.latitude <= lats.max()! + dLat
            && p.longitude >= lons.min()! - dLon && p.longitude <= lons.max()! + dLon
    }

    // MARK: Rechnen

    /// Lokale ebene Koordinaten in km (genau genug für ein Skigebiet).
    private static func local(_ p: GeoPoint, origin: GeoPoint) -> (Double, Double) {
        ((p.longitude - origin.longitude) * 111.32 * cos(origin.latitude * .pi / 180),
         (p.latitude - origin.latitude) * 110.54)
    }

    private static func distance(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        ((a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1)).squareRoot()
    }

    private static func kernel(_ r: Double) -> Double { r > 0 ? r * r * log(r) : 0 }

    /// Gauß-Elimination mit Spaltenpivot.
    private static func solve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        var m = matrix
        var b = rhs
        let n = b.count
        for col in 0..<n {
            guard let pivot = (col..<n).max(by: { abs(m[$0][col]) < abs(m[$1][col]) }),
                  abs(m[pivot][col]) > 1e-12 else { return nil }
            m.swapAt(col, pivot)
            b.swapAt(col, pivot)
            for row in 0..<n where row != col {
                let f = m[row][col] / m[col][col]
                guard f != 0 else { continue }
                for k in col..<n { m[row][k] -= f * m[col][k] }
                b[row] -= f * b[col]
            }
        }
        return (0..<n).map { b[$0] / m[$0][$0] }
    }
}
