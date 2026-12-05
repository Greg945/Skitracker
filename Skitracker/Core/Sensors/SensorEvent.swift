import Foundation

/// Ein GPS-Messpunkt, unabhängig von CoreLocation.
nonisolated struct LocationReading: Hashable, Codable, Sendable {
    var timestamp: Date
    var coordinate: GeoPoint
    /// Höhe über Meer laut GPS (m), nil wenn unbekannt.
    var altitude: Double?
    var horizontalAccuracy: Double
    var verticalAccuracy: Double?
    /// Geschwindigkeit in m/s (Doppler), nil wenn ungültig.
    var speed: Double?
    var speedAccuracy: Double?
    /// Kurs in Grad, nil wenn ungültig.
    var course: Double?
}

/// Barometer-Messung. `relativeAltitude` ist relativ zum Start der Messung.
nonisolated struct AltitudeReading: Hashable, Codable, Sendable {
    var timestamp: Date
    var relativeAltitude: Double   // m
    var pressure: Double?          // kPa
}

/// Ergebnis des Bewegungs-Coprozessors.
nonisolated struct ActivityReading: Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case stationary, walking, running, automotive, cycling, unknown
    }
    enum Confidence: String, Codable, Sendable { case low, medium, high }

    var timestamp: Date
    var kind: Kind
    var confidence: Confidence
}

/// Alles, was Sensoren liefern, in einem Strom. Neue Sensoren = neuer Fall.
nonisolated enum SensorEvent: Hashable, Sendable {
    case location(LocationReading)
    case altitude(AltitudeReading)
    case activity(ActivityReading)

    var timestamp: Date {
        switch self {
        case .location(let r): r.timestamp
        case .altitude(let r): r.timestamp
        case .activity(let r): r.timestamp
        }
    }
}
