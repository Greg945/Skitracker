import Foundation

/// Geografische Position (WGS84). Eigener Typ statt `CLLocationCoordinate2D`,
/// damit `Core` ohne Apple-Frameworks testbar bleibt.
nonisolated struct GeoPoint: Hashable, Codable, Sendable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
            && !(latitude == 0 && longitude == 0)
    }
}
