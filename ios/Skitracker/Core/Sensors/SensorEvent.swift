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
    /// Genauigkeit des Kurses in Grad, nil wenn unbekannt.
    var courseAccuracy: Double? = nil
}

/// Barometer-Messung. `relativeAltitude` ist relativ zum Start der Messung.
nonisolated struct AltitudeReading: Hashable, Codable, Sendable {
    var timestamp: Date
    var relativeAltitude: Double   // m
    var pressure: Double?          // kPa
}

/// Absolute Höhe über Meer vom iPhone selbst (`CMAltimeter`, Barometer und GPS von Apple fusioniert).
/// Viel ruhiger als die GPS-Höhe; ab iPhone 12 verfügbar.
nonisolated struct AbsoluteAltitudeReading: Hashable, Codable, Sendable {
    var timestamp: Date
    var altitude: Double           // m über Meer
    /// Geschätzte Genauigkeit (1 σ, m).
    var accuracy: Double
    /// Auflösung der Messung (m).
    var precision: Double
}

/// Zusammenfassung der Bewegungssensoren (Beschleunigung + Gyroskop) über etwa eine Sekunde.
/// Bewusst verdichtet statt Rohwerte mit 25 Hz: billig zu verarbeiten und zu speichern.
nonisolated struct MotionReading: Hashable, Codable, Sendable {
    var timestamp: Date
    /// Stärkster Stoß (Beschleunigung ohne Schwerkraft) im Zeitraum, in g.
    var peakAcceleration: Double
    /// Effektivwert der Beschleunigung ohne Schwerkraft (Vibration), in g.
    var vibration: Double
    /// Effektivwert der Drehrate, rad/s.
    var rotation: Double
    var sampleCount: Int
    /// Technik-Werte (`MotionFeatureExtractor`), nil bei älteren Aufzeichnungen.
    /// Stärkste Drehrate um die senkrechte Achse (geglättet), rad/s; positiv = Linkskurve.
    var yawRate: Double? = nil
    /// Wechsel zwischen Links- und Rechtskurve in diesem Zeitraum.
    var turnSwitches: Int? = nil
    /// Höchste und niedrigste Gesamtbeschleunigung (mit Schwerkraft, geglättet), in g.
    var maxG: Double? = nil
    var minG: Double? = nil
    /// Flugzeit (s) eines in diesem Zeitraum beendeten Sprungs, 0 = keiner.
    var airtime: Double? = nil
    /// Mittlere Drehrate um die Senkrechte, rad/s (nil bei älteren Aufzeichnungen).
    var meanYawRate: Double? = nil
    /// Drehwinkel um die Senkrechte in diesem Zeitraum, rad.
    var yawAngle: Double? = nil
    /// Wie lange (s) vor `timestamp` die stärkste Drehrate (`yawRate`) lag.
    var peakAge: Double? = nil
}

/// Ergebnis des Bewegungs-Coprozessors.
nonisolated struct ActivityReading: Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case stationary, walking, running, automotive, cycling, unknown
    }
    enum Confidence: String, Codable, Sendable { case low, medium, high }

    /// Wann die Meldung kam. (Nicht der Beginn der Aktivität: der kann Stunden zurückliegen.)
    var timestamp: Date
    var kind: Kind
    var confidence: Confidence
    /// Seit wann diese Aktivität laut Bewegungs-Coprozessor gilt.
    var since: Date? = nil
}

/// Alles, was Sensoren liefern, in einem Strom. Neue Sensoren = neuer Fall.
nonisolated enum SensorEvent: Hashable, Sendable {
    case location(LocationReading)
    case altitude(AltitudeReading)
    case activity(ActivityReading)
    case absoluteAltitude(AbsoluteAltitudeReading)
    case motion(MotionReading)
    /// IMU-Rohdaten (etwa 1 Paket pro Sekunde), nur wenn der Plan sie speichert (Fusion).
    case imu(ImuBatch)

    var timestamp: Date {
        switch self {
        case .location(let r): r.timestamp
        case .altitude(let r): r.timestamp
        case .activity(let r): r.timestamp
        case .absoluteAltitude(let r): r.timestamp
        case .motion(let r): r.timestamp
        case .imu(let b): b.timestamp
        }
    }
}
