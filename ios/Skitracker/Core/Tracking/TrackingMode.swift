import Foundation

/// Wofür ein Tag aufgezeichnet wird. Bestimmt alle Schwellwerte von Filter, Erkennung und
/// Akku-Steuerung und wird am Tag gespeichert, damit spätere Neuberechnungen dieselben Werte nehmen.
nonisolated enum TrackingMode: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Normaler Skitag.
    case ski
    /// Testmodus zu Fuß: dieselbe Kette (Sensoren → Engine → Erkennung → Speicher), aber mit
    /// Schwellwerten für Gehtempo. Bergab/flach gehen = „Abfahrt“, bergauf gehen = „Liftfahrt“,
    /// stehen = Pause. Zählt nicht in Statistik und Rekorden.
    case walkingTest

    var id: String { rawValue }

    var trackingTuning: TrackingTuning {
        var t = TrackingTuning()
        switch self {
        case .ski: break
        case .walkingTest:
            // Gehen: ~1,3 m/s. Strecke soll schon ab langsamem Gehen zählen.
            t.stationarySpeed = 0.3
            // In der Stadt ist GPS oft schlechter als am freien Berg.
            t.maxHorizontalAccuracy = 35
            t.motion.minLeanSpeed = 1
        }
        return t
    }

    var segmentTuning: SegmentTuning {
        var t = SegmentTuning()
        switch self {
        case .ski: break
        case .walkingTest:
            // Barometer-Rauschen ±0,3 m: breiteres Fenster, damit 0,05 m/s Steigen messbar ist.
            t.verticalWindow = 15
            t.stationarySpeed = 0.35
            // Bergauf gehen (ab ~5 % Steigung) = „Lift“.
            t.liftClimbRate = 0.06
            t.runSinkRate = 0.05
            // Flaches Gehen zählt als „Abfahrt“, sonst gäbe es in der Ebene nichts zu sehen.
            t.flatRunSpeed = 0.7
            t.minSegmentDuration = 10
            // An der Ampel warten (> 45 s) beendet die „Abfahrt“.
            t.maxRunInterruption = 45
            t.minLiftAscent = 4
            t.minLiftDuration = 20
            t.minRunDescent = 0
            t.minRunMaxSpeed = 0.7
            t.maxQueueDuration = 10 * 60
            t.altitudeHysteresis = 1
        }
        return t
    }

    var powerTuning: PowerPolicy.Tuning {
        var t = PowerPolicy.Tuning()
        switch self {
        case .ski: break
        case .walkingTest:
            t.stationarySpeed = 0.3
            t.wakeSpeed = 0.6
            t.wakeAltitudeChange = 2
            t.liftClimbRate = 0.1
            t.liftExitClimbRate = 0.03
            // Zu Fuß reicht schon leichtes Bergauf (oder GPS-Rauschen) für „Lift“; gedrosselt fehlten dann ~35 s Weg.
            t.allowsLiftThrottle = false
        }
        return t
    }

    /// Ab diesem Tempo gilt man für den Auto-Stopp als „in Bewegung“, m/s.
    var movementSpeed: Double { self == .ski ? 1.5 : 0.5 }

    /// Sturz-Hinweis und „Skigebiet verlassen“ ergeben nur beim Skifahren Sinn.
    var usesSkiSafetyRules: Bool { self == .ski }
}
