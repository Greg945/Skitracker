import Foundation

/// Alle Schwellwerte für Filter und Fusion an einer Stelle. In Tests anpassbar.
/// DEVICE-VERIFY: Werte mit echten Skitagen (Rohdaten-Aufzeichnung) nachjustieren.
///
/// Wird mit dem Engine-Zustand gespeichert: Beim Lesen fehlen bei älteren Ständen neue Felder,
/// deshalb dekodiert `init(from:)` tolerant und nimmt dann den Standardwert.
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
    /// Absolute Höhe des iPhones (Apple-Fusion) nur nutzen, wenn ihre Genauigkeit besser ist (m).
    /// Am iPhone 14 drinnen gemessen: ±10 m (8.12.2026).
    var maxAbsoluteAltitudeAccuracy: Double = 20
    /// Wie stark die absolute Höhe die Barometer-Drift pro Messung (≈ 1 Hz) korrigiert (0…1).
    /// Sie ist viel ruhiger als die GPS-Höhe und darf deshalb kräftiger ziehen.
    var absoluteAltitudeCorrectionGain: Double = 0.05
    /// So lange (s) nach der letzten absoluten Höhe korrigiert die (zappeligere) GPS-Höhe nicht.
    var absoluteAltitudeHold: TimeInterval = 30
    /// Beim Start liefert iOS oft einen zwischengespeicherten, alten Standort. Punkte, die beim
    /// Eintreffen älter sind als das (s), werden bis zum ersten frischen Punkt verworfen.
    var maxLocationAgeAtStart: TimeInterval = 10
    /// Technik-Erkennung aus den Bewegungssensoren (Kurven, Aufkanten, Sprünge).
    var motion = MotionTuning()
    /// Sensorfusion je Abfahrt (FUSION_PLAN 5).
    var fusion = FusionTuning()
    /// Schwunganalyse aus der fusionierten Bahn (FUSION_PLAN 6.2).
    var turns = TurnTuning()

    static let standard = TrackingTuning()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TrackingTuning()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        maxHorizontalAccuracy = value(.maxHorizontalAccuracy, d.maxHorizontalAccuracy)
        maxPlausibleSpeed = value(.maxPlausibleSpeed, d.maxPlausibleSpeed)
        stationarySpeed = value(.stationarySpeed, d.stationarySpeed)
        maxSpeedAccuracy = value(.maxSpeedAccuracy, d.maxSpeedAccuracy)
        maxSpeedConsecutiveSamples = value(.maxSpeedConsecutiveSamples, d.maxSpeedConsecutiveSamples)
        speedSmoothing = value(.speedSmoothing, d.speedSmoothing)
        altitudeHysteresis = value(.altitudeHysteresis, d.altitudeHysteresis)
        altitudeGPSCorrectionGain = value(.altitudeGPSCorrectionGain, d.altitudeGPSCorrectionGain)
        maxVerticalAccuracy = value(.maxVerticalAccuracy, d.maxVerticalAccuracy)
        maxGapForDistance = value(.maxGapForDistance, d.maxGapForDistance)
        maxAbsoluteAltitudeAccuracy = value(.maxAbsoluteAltitudeAccuracy, d.maxAbsoluteAltitudeAccuracy)
        absoluteAltitudeCorrectionGain = value(.absoluteAltitudeCorrectionGain, d.absoluteAltitudeCorrectionGain)
        absoluteAltitudeHold = value(.absoluteAltitudeHold, d.absoluteAltitudeHold)
        maxLocationAgeAtStart = value(.maxLocationAgeAtStart, d.maxLocationAgeAtStart)
        motion = value(.motion, d.motion)
        fusion = value(.fusion, d.fusion)
        turns = value(.turns, d.turns)
    }
}
