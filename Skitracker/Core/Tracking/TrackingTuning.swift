import Foundation

/// Alle Schwellwerte für Filter und Fusion an einer Stelle. In Tests anpassbar.
/// DEVICE-VERIFY: Werte mit echten Skitagen (Rohdaten-Aufzeichnung) nachjustieren.
nonisolated struct TrackingTuning: Codable, Hashable, Sendable {
    /// GPS-Punkte mit schlechterer Genauigkeit (m) werden verworfen.
    var maxHorizontalAccuracy: Double = 25
    /// Schneller als das (m/s) zwischen zwei Punkten = Sprung/Ausreißer. 45 m/s ≈ 162 km/h.
    var maxPlausibleSpeed: Double = 45
    /// Unter dieser Geschwindigkeit (m/s) gilt man als stehend; Strecke wird nicht gezählt.
    var stationarySpeed: Double = 1.0
    /// Doppler-Geschwindigkeit nur nutzen, wenn ihre Genauigkeit besser ist (m/s).
    var maxSpeedAccuracy: Double = 2.0
    /// Höchstgeschwindigkeit zählt erst, wenn so viele Punkte hintereinander mindestens so schnell waren.
    var maxSpeedConsecutiveSamples: Int = 3
    /// Glättung der angezeigten Geschwindigkeit (0…1, höher = reaktiver).
    var speedSmoothing: Double = 0.5
    /// Höhenmeter erst zählen, wenn sich die Höhe so weit (m) in eine Richtung bewegt hat.
    var altitudeHysteresis: Double = 2.0
    /// Wie stark GPS-Höhe die Barometer-Drift pro Messung korrigiert (0…1).
    var altitudeGPSCorrectionGain: Double = 0.02
    /// GPS-Höhe nur zur Korrektur nutzen, wenn ihre Genauigkeit besser ist (m).
    var maxVerticalAccuracy: Double = 15
    /// Lücke (s), ab der zwei Punkte nicht mehr verbunden werden (Funkloch, Pause).
    var maxGapForDistance: TimeInterval = 120

    static let standard = TrackingTuning()
}
