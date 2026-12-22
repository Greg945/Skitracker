import Foundation

/// Höhenmodell des Geländes (FUSION_PLAN Phase 7). Core kennt nur diese Schnittstelle; die
/// Umsetzung (Mapterhorn-Kacheln aus `terrain.pmtiles`) liegt in `Infrastructure/Terrain`.
nonisolated protocol ElevationModel: Sendable {
    /// Geländehöhe (m über Meer) an einer Stelle, nil außerhalb der Daten.
    func elevation(latitude: Double, longitude: Double) -> Double?
    /// Gröbere Höhe, die auch weit außerhalb des Skigebiets reicht (Berghorizont).
    func coarseElevation(latitude: Double, longitude: Double) -> Double?
}

nonisolated extension ElevationModel {
    func coarseElevation(latitude: Double, longitude: Double) -> Double? {
        elevation(latitude: latitude, longitude: longitude)
    }

    /// Hangneigung (Grad) und Falllinie (Azimut in Grad, wohin es bergab geht) aus der Höhe ringsum.
    /// `step`: Abstand der Stützstellen (m), etwa eine Rasterweite des Modells.
    func slope(latitude: Double, longitude: Double, step: Double = 15) -> (degrees: Double, fallLine: Double)? {
        let dLat = step / 111_195
        let dLon = step / (111_195 * cos(latitude * .pi / 180))
        guard let n = elevation(latitude: latitude + dLat, longitude: longitude),
              let s = elevation(latitude: latitude - dLat, longitude: longitude),
              let e = elevation(latitude: latitude, longitude: longitude + dLon),
              let w = elevation(latitude: latitude, longitude: longitude - dLon) else { return nil }
        let gN = (n - s) / (2 * step), gE = (e - w) / (2 * step)
        let g = (gN * gN + gE * gE).squareRoot()
        let azimuth = (atan2(-gE, -gN) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return (atan(g) * 180 / .pi, azimuth)
    }
}
