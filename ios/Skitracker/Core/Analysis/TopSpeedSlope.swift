import Foundation

/// Wie steil es an der schnellsten Stelle einer Abfahrt war, und das Tempo entlang des Hangs.
///
/// Annahme: Das iPhone meldet das waagrechte Tempo (Apple beschreibt es nicht genauer). Auf dem Hang ist man dann um 1/cos der
/// Neigung schneller, bei 40 % Gefälle 8 %. „Spitze“ bleibt überall der gemessene Wert, damit Tage vergleichbar bleiben.
/// Das Gefälle kommt aus dem Geländemodell: Die GPS-Höhe schwankt zu stark.
nonisolated struct TopSpeedSlope: Equatable, Sendable {
    /// Gefälle in Fahrtrichtung, Prozent; negativ = bergauf.
    var gradient: Double
    /// Geschätztes Tempo entlang des Hangs, m/s.
    var speed: Double

    /// Halbe Messlänge um die schnellste Stelle, m.
    static let halfLength = 30.0
    /// Mehr ist ein Fehler im Gelände oder im Ort, Prozent.
    static let maxGradient = 100.0

    init?(_ run: Segment, points: [TrackPoint], terrain: any ElevationModel) {
        guard run.kind == .run, run.startIndex >= 0, run.startIndex <= run.endIndex, run.endIndex < points.count,
              let top = SpeedHeatmap.index(ofTopSpeed: run.maxSpeed, in: Array(points[run.startIndex...run.endIndex])) else { return nil }
        func walk(_ step: Int) -> (index: Int, way: Double) {
            var i = run.startIndex + top, way = 0.0
            while way < Self.halfLength, (run.startIndex...run.endIndex).contains(i + step) {
                way += GeoMath.distance(points[i].coordinate, points[i + step].coordinate)
                i += step
            }
            return (i, way)
        }
        let a = walk(-1), b = walk(1), way = a.way + b.way
        let from = points[a.index].coordinate, to = points[b.index].coordinate
        guard way >= Self.halfLength,
              let high = terrain.elevation(latitude: from.latitude, longitude: from.longitude),
              let low = terrain.elevation(latitude: to.latitude, longitude: to.longitude) else { return nil }
        let slope = (high - low) / way
        guard abs(slope) * 100 <= Self.maxGradient else { return nil }
        gradient = slope * 100
        speed = run.maxSpeed * (1 + slope * slope).squareRoot()
    }
}
