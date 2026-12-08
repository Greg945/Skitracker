import Foundation

/// Ein Messkanal im Sensor-Labor (z. B. die x-Achse des Beschleunigungssensors).
nonisolated struct LabChannel: Hashable, Sendable {
    var name: String
    var unit: String
    /// Nachkommastellen in der Anzeige.
    var digits = 2
    /// Als Kurve zeichnen (Breite/Länge z. B. nur als Zahl).
    var charted = true
}

/// Alle Sensoren, die das Sensor-Labor (Einstellungen → Entwickler) einzeln zeigen kann, ähnlich wie
/// phyphox. Reine Beschreibung ohne Apple-Frameworks; gelesen werden sie vom `LabSensorReader`.
nonisolated enum LabSensor: String, CaseIterable, Identifiable, Sendable {
    case acceleration, linearAcceleration, gravity, gyroscope, attitude
    case pressure, absoluteAltitude, magnetometer, heading
    case gps, altitudeComparison

    var id: String { rawValue }

    enum Group: String, CaseIterable, Sendable { case motion, environment, location }

    var group: Group {
        switch self {
        case .acceleration, .linearAcceleration, .gravity, .gyroscope, .attitude: .motion
        case .pressure, .absoluteAltitude, .magnetometer, .heading: .environment
        case .gps, .altitudeComparison: .location
        }
    }

    var channels: [LabChannel] {
        switch self {
        case .acceleration, .linearAcceleration:
            Self.axes(unit: "m/s²") + [LabChannel(name: "|a|", unit: "m/s²")]
        case .gravity:
            Self.axes(unit: "m/s²")
        case .gyroscope:
            Self.axes(unit: "°/s", digits: 1) + [LabChannel(name: "|ω|", unit: "°/s", digits: 1)]
        case .attitude:
            [LabChannel(name: "Nicken", unit: "°", digits: 1), LabChannel(name: "Rollen", unit: "°", digits: 1),
             LabChannel(name: "Gieren", unit: "°", digits: 1)]
        case .pressure:
            [LabChannel(name: "Luftdruck", unit: "hPa", digits: 2), LabChannel(name: "Höhe relativ", unit: "m", digits: 2)]
        case .absoluteAltitude:
            [LabChannel(name: "Höhe", unit: "m", digits: 1), LabChannel(name: "Genauigkeit", unit: "m", digits: 1),
             LabChannel(name: "Auflösung", unit: "m", digits: 2)]
        case .magnetometer:
            Self.axes(unit: "µT", digits: 1) + [LabChannel(name: "|B|", unit: "µT", digits: 1)]
        case .heading:
            [LabChannel(name: "Magnetisch", unit: "°", digits: 0), LabChannel(name: "Geografisch", unit: "°", digits: 0),
             LabChannel(name: "Genauigkeit", unit: "°", digits: 0)]
        case .gps:
            [LabChannel(name: "Tempo", unit: "km/h", digits: 1), LabChannel(name: "Höhe", unit: "m", digits: 1),
             LabChannel(name: "± Horizontal", unit: "m", digits: 1), LabChannel(name: "± Vertikal", unit: "m", digits: 1),
             LabChannel(name: "± Tempo", unit: "km/h", digits: 1), LabChannel(name: "Kurs", unit: "°", digits: 0),
             LabChannel(name: "Breite", unit: "°", digits: 6, charted: false),
             LabChannel(name: "Länge", unit: "°", digits: 6, charted: false)]
        case .altitudeComparison:
            [LabChannel(name: "GPS", unit: "m", digits: 1), LabChannel(name: "Absolut", unit: "m", digits: 1),
             LabChannel(name: "Barometer", unit: "m", digits: 1)]
        }
    }

    /// Alle Kanäle in einem Diagramm (gleiche Größe, z. B. Höhen) statt einem je Kanal.
    var combinedChart: Bool { self == .altitudeComparison }

    /// Ob die Abtastrate wählbar ist (Bewegungssensoren).
    var supportsRate: Bool { group == .motion || self == .magnetometer }

    static let rates: [Double] = [10, 50, 100]

    private static func axes(unit: String, digits: Int = 2) -> [LabChannel] {
        ["x", "y", "z"].map { LabChannel(name: $0, unit: unit, digits: digits) }
    }
}

/// Neigungsmesser für das Experiment „Hangneigung“: iPhone flach auf den Hang legen.
nonisolated enum Inclinometer {
    /// Neigung der Bildschirmebene gegen die Waagerechte, in Grad (0 = flach, 90 = senkrecht).
    static func slopeDegrees(gravityX x: Double, y: Double, z: Double) -> Double? {
        let g = (x * x + y * y + z * z).squareRoot()
        guard g > 0.1 else { return nil }
        return acos(min(1, abs(z) / g)) * 180 / .pi
    }

    /// Gefälle in Prozent (100 % = 45°).
    static func percent(degrees: Double) -> Double {
        guard degrees < 89.9 else { return .infinity }
        return tan(degrees * .pi / 180) * 100
    }

    /// Grobe Einordnung wie bei Pisten in Österreich: blau bis 25 %, rot bis 40 %, darüber schwarz.
    enum Rating: Sendable { case blue, red, black }

    static func rating(percent: Double) -> Rating {
        percent <= 25 ? .blue : percent <= 40 ? .red : .black
    }
}
