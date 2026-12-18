import Foundation

/// Texte und Symbole der Sensoren im Sensor-Labor.
extension LabSensor {
    var title: String {
        switch self {
        case .acceleration: "Beschleunigung"
        case .linearAcceleration: "Beschleunigung ohne g"
        case .gravity: "Schwerkraft"
        case .gyroscope: "Gyroskop"
        case .attitude: "Lage"
        case .pressure: "Luftdruck"
        case .absoluteAltitude: "Höhe absolut"
        case .magnetometer: "Magnetfeld"
        case .heading: "Kompass"
        case .gps: "GPS"
        case .altitudeComparison: "Höhen-Vergleich"
        }
    }

    var systemImage: String {
        switch self {
        case .acceleration: "move.3d"
        case .linearAcceleration: "arrow.up.and.down.and.arrow.left.and.right"
        case .gravity: "arrow.down.to.line"
        case .gyroscope: "gyroscope"
        case .attitude: "iphone.gen3.radiowaves.left.and.right"
        case .pressure: "barometer"
        case .absoluteAltitude: "mountain.2"
        case .magnetometer: "dot.radiowaves.left.and.right"
        case .heading: "location.north.line"
        case .gps: "location.fill"
        case .altitudeComparison: "chart.line.uptrend.xyaxis"
        }
    }

    /// Was der Sensor misst.
    var summary: String {
        switch self {
        case .acceleration: "Beschleunigungssensor roh, mit Erdanziehung (in Ruhe zeigt |a| ≈ 9,81 m/s²)."
        case .linearAcceleration: "Beschleunigung ohne Erdanziehung (Apple rechnet sie mit dem Gyroskop heraus). Stöße, Vibrationen, G-Kräfte."
        case .gravity: "Richtung der Erdanziehung relativ zum iPhone. Daraus kommen Neigung und Hangwinkel."
        case .gyroscope: "Drehrate um die drei Achsen."
        case .attitude: "Lage im Raum: Nicken, Rollen und Gieren (aus Beschleunigung und Gyroskop fusioniert)."
        case .pressure: "Luftdruck und die daraus berechnete relative Höhe seit Messbeginn. Sehr fein, driftet aber mit dem Wetter."
        case .absoluteAltitude: "Höhe über Meer, die das iPhone selbst aus Barometer und GPS fusioniert, mit Genauigkeit."
        case .magnetometer: "Kalibriertes Magnetfeld (Erdmagnetfeld etwa 25–65 µT). Metall und Lifte stören es."
        case .heading: "Himmelsrichtung, in die das iPhone oben zeigt, magnetisch und geografisch."
        case .gps: "Tempo (Doppler), Höhe und Genauigkeit im Navigationsmodus. Draußen mit freier Sicht zum Himmel messen."
        case .altitudeComparison: "GPS-Höhe, absolute Höhe des iPhones und Barometer gleichzeitig. Zeigt, warum die Aufzeichnung das Barometer für Höhenmeter nimmt."
        }
    }

    /// Wofür die Aufzeichnung den Sensor nutzt.
    var usage: String {
        switch self {
        case .acceleration, .linearAcceleration, .gyroscope:
            "Aufzeichnung: nur im Profil „Präzise“ (25 Hz, je Sekunde verdichtet) für den Sturz-Hinweis. Sonst aus, weil das Gyroskop dauerhaft Strom braucht."
        case .gravity, .attitude:
            "Aufzeichnung: nicht genutzt. Nützlich als Neigungsmesser (Experiment „Hangneigung“)."
        case .pressure:
            "Aufzeichnung: immer. Liefert Höhenmeter, Lift-Erkennung und weckt GPS aus der Auto-Pause. Fast stromlos."
        case .absoluteAltitude:
            "Aufzeichnung: immer, falls vorhanden. Korrigiert die Barometer-Drift, ruhiger als die GPS-Höhe."
        case .magnetometer, .heading:
            "Aufzeichnung: nicht genutzt. Bringt fürs Tracking nichts und wird von Liftstützen gestört."
        case .gps:
            "Aufzeichnung: immer. Position, Tempo und Strecke; die Genauigkeit regelt das Akku-Profil."
        case .altitudeComparison:
            "Aufzeichnung: Barometer für Änderungen, absolute Höhe für den Bezug, GPS-Höhe nur als Ersatz."
        }
    }
}

extension LabSensor.Group {
    var title: String {
        switch self {
        case .motion: "Bewegung"
        case .environment: "Umgebung"
        case .location: "Ort und Höhe"
        }
    }
}
