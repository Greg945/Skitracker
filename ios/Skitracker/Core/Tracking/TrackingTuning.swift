import Foundation

/// Alle Schwellwerte für Filter und Fusion an einer Stelle. In Tests anpassbar.
/// DEVICE-VERIFY: Werte mit echten Skitagen (Rohdaten-Aufzeichnung) nachjustieren.
///
/// Wird mit dem Engine-Zustand gespeichert: Beim Lesen fehlen bei älteren Ständen neue Felder,
/// deshalb dekodiert `init(from:)` tolerant und nimmt dann den Standardwert.
nonisolated struct TrackingTuning: Codable, Hashable, Sendable {
    /// GPS-Punkte mit schlechterer Genauigkeit (m) werden verworfen.
    var maxHorizontalAccuracy: Double = 25
    /// Bis hier zählt ein grober Ort, m, wenn so lange kein besserer kam, s, und das Doppler-Tempo verlässlich ist. Sonst ginge bei
    /// dauernd schlechtem Empfang (tief in der Jacke, Gondel, Wald) der ganze Tag verloren.
    /// DEVICE-VERIFY: bisher nur mit künstlich verschlechterten Replays geprüft.
    var maxCoarseAccuracy: Double = 60
    var coarseAfter: TimeInterval = 3
    /// Schneller als das (m/s) zwischen zwei Punkten = Sprung/Ausreißer. 45 m/s ≈ 162 km/h.
    var maxPlausibleSpeed: Double = 45
    /// Unter dieser Geschwindigkeit (m/s) gilt man als stehend; Strecke wird nicht gezählt.
    var stationarySpeed: Double = 1.0
    /// Doppler-Geschwindigkeit nur nutzen, wenn ihre Genauigkeit besser ist (m/s).
    var maxSpeedAccuracy: Double = 2.0
    /// So stark (m/s²) kann man beim Skifahren höchstens beschleunigen bzw. bremsen (`SpeedGate`). Beschleunigen begrenzt
    /// die Schwerkraft (45° ≈ 7 m/s²); beim Bremsen lässt der Wert auch harte Stürze durch.
    var maxAcceleration: Double = 8
    var maxDeceleration: Double = 25
    /// Ein unmöglicher Tempo-Sprung zählt erst, wenn so viele Messungen hintereinander zueinander passen.
    var speedOutlierConfirmations: Int = 3
    /// Nach einer längeren Lücke (s) lässt sich ein Sprung nicht mehr beurteilen.
    var maxSpeedCheckGap: TimeInterval = 5
    /// Kommt so lange (s) kein GPS-Punkt, bleibt der Tacho nicht auf dem letzten Wert stehen: Weiter als
    /// `speedHoldDistance` (m) ist man in der Zeit nicht gekommen, sonst gäbe es einen Punkt.
    var speedHoldTime: TimeInterval = 4
    var speedHoldDistance: Double = 20
    /// Ohne Doppler: Tempo aus den Positionen über so viele Sekunden, sonst wird GPS-Zittern zu Tempo und Strecke.
    var positionSpeedWindow: TimeInterval = 10
    /// Höchstgeschwindigkeit zählt erst, wenn so viele Punkte hintereinander mindestens so schnell waren.
    var maxSpeedConsecutiveSamples: Int = 3
    /// Wie schnell sich das Tempo beim Skifahren von selbst ändert (m/s je √s): Gewicht der neuen Messung gegen die alten
    /// (`SpeedEstimator`). 1,5 trifft in den Fusions-Replays das wahre Tempo bei gutem Empfang auf 0,15 m/s (die feste Glättung
    /// davor: 0,6–0,7) und ist bei schlechtem Empfang (± 1,5 m/s) gleich gut.
    var speedProcessNoise: Double = 1.5
    /// Genauigkeit des Tempos aus Positionen statt Doppler, m/s.
    var positionSpeedAccuracy: Double = 1.5
    /// Ein Ort nach einem „unmöglichen“ Sprung gilt, wenn so viele Punkte hintereinander zueinander passen: Dann war der
    /// alte Ort falsch.
    var jumpConfirmations: Int = 3
    /// War der alte Ort gut belegt (so viele Punkte seit dem letzten Sprung), muss der neue zusätzlich so lange (s) halten:
    /// Eine Reflexion dauert oft nur Sekunden und machte sonst Zacken quer über die Karte.
    var establishedFixes: Int = 60
    var jumpConfirmTime: TimeInterval = 10
    /// Nach einem Sprung gilt der Weg zurück zum alten Ort sofort, höchstens so lange (s) danach.
    var jumpReturnTime: TimeInterval = 300
    /// Kleiner Ortssprung: Der Ort bewegt sich in höchstens `hopMaxStep` s weiter als `hopSpeedFactor` × Doppler-Tempo + `hopMargin` m
    /// (plus beide Ungenauigkeiten). Höchstens `maxHops` Punkte in Folge fallen weg: Bleibt der neue Ort, gilt er.
    var hopMaxStep: TimeInterval = 3
    var hopSpeedFactor: Double = 1.5
    var hopMargin: Double = 10
    var maxHops: Int = 1
    /// Doppler-Tempo gegen den Weg der letzten Sekunden (`DopplerCheck`): Fenster (s), größter Abstand zweier Punkte (s) und
    /// erlaubter Unterschied (m/s). In den Replays liegen beide höchstens 1,3 m/s auseinander.
    var dopplerCheckWindow: TimeInterval = 4
    var dopplerCheckMaxStep: TimeInterval = 2.5
    var dopplerCheckTolerance: Double = 6
    /// Höhenmeter erst zählen, wenn sich die Höhe so weit (m) in eine Richtung bewegt hat
    /// (Barometer-Modus; im GPS-Modus gilt `vertical.gpsHysteresis`).
    var altitudeHysteresis: Double = 2.0
    /// Lücke (s), ab der zwei Punkte nicht mehr verbunden werden (Funkloch, Pause).
    var maxGapForDistance: TimeInterval = 120
    /// Absolute Höhe des iPhones (Apple-Fusion) nur als Startwert ohne GPS nutzen, wenn ihre Genauigkeit
    /// besser ist (m). Sie beruht auf demselben Barometer und springt beim Neukalibrieren (KORREKTUR2 1).
    var maxAbsoluteAltitudeAccuracy: Double = 20
    /// Höhe: Barometer-Prüfung und GPS-Höhenfilter (`VerticalEstimator`).
    var vertical = VerticalTuning()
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
        maxCoarseAccuracy = value(.maxCoarseAccuracy, d.maxCoarseAccuracy)
        coarseAfter = value(.coarseAfter, d.coarseAfter)
        maxPlausibleSpeed = value(.maxPlausibleSpeed, d.maxPlausibleSpeed)
        stationarySpeed = value(.stationarySpeed, d.stationarySpeed)
        maxSpeedAccuracy = value(.maxSpeedAccuracy, d.maxSpeedAccuracy)
        maxAcceleration = value(.maxAcceleration, d.maxAcceleration)
        maxDeceleration = value(.maxDeceleration, d.maxDeceleration)
        speedOutlierConfirmations = value(.speedOutlierConfirmations, d.speedOutlierConfirmations)
        maxSpeedCheckGap = value(.maxSpeedCheckGap, d.maxSpeedCheckGap)
        speedHoldTime = value(.speedHoldTime, d.speedHoldTime)
        speedHoldDistance = value(.speedHoldDistance, d.speedHoldDistance)
        positionSpeedWindow = value(.positionSpeedWindow, d.positionSpeedWindow)
        maxSpeedConsecutiveSamples = value(.maxSpeedConsecutiveSamples, d.maxSpeedConsecutiveSamples)
        speedProcessNoise = value(.speedProcessNoise, d.speedProcessNoise)
        positionSpeedAccuracy = value(.positionSpeedAccuracy, d.positionSpeedAccuracy)
        jumpConfirmations = value(.jumpConfirmations, d.jumpConfirmations)
        establishedFixes = value(.establishedFixes, d.establishedFixes)
        jumpConfirmTime = value(.jumpConfirmTime, d.jumpConfirmTime)
        jumpReturnTime = value(.jumpReturnTime, d.jumpReturnTime)
        hopMaxStep = value(.hopMaxStep, d.hopMaxStep)
        hopSpeedFactor = value(.hopSpeedFactor, d.hopSpeedFactor)
        hopMargin = value(.hopMargin, d.hopMargin)
        maxHops = value(.maxHops, d.maxHops)
        dopplerCheckWindow = value(.dopplerCheckWindow, d.dopplerCheckWindow)
        dopplerCheckMaxStep = value(.dopplerCheckMaxStep, d.dopplerCheckMaxStep)
        dopplerCheckTolerance = value(.dopplerCheckTolerance, d.dopplerCheckTolerance)
        altitudeHysteresis = value(.altitudeHysteresis, d.altitudeHysteresis)
        maxGapForDistance = value(.maxGapForDistance, d.maxGapForDistance)
        maxAbsoluteAltitudeAccuracy = value(.maxAbsoluteAltitudeAccuracy, d.maxAbsoluteAltitudeAccuracy)
        maxLocationAgeAtStart = value(.maxLocationAgeAtStart, d.maxLocationAgeAtStart)
        vertical = value(.vertical, d.vertical)
        motion = value(.motion, d.motion)
        fusion = value(.fusion, d.fusion)
        turns = value(.turns, d.turns)
    }
}
