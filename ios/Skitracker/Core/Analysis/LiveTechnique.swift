import Foundation

/// Technik-Werte während der Aufnahme (für „Heute“): aktueller Aufkantwinkel und G-Kraft,
/// dazu Tageswerte. Wird Punkt für Punkt fortgeschrieben, nicht neu berechnet.
nonisolated struct LiveTechnique: Equatable, Sendable {
    /// Aufkantwinkel des letzten Punkts, Grad; positiv = Linkskurve. nil = zu langsam / keine Daten.
    var currentLean: Double?
    /// G-Kraft der letzten Sekunde.
    var currentG: Double?
    /// Kurvenradius des letzten Punkts, m (nil = geradeaus oder zu langsam).
    var currentRadius: Double?
    /// Zeit des letzten Punkts mit Bewegungsdaten.
    var lastMotion: Date?
    /// Zeit des letzten Punkts überhaupt (Sensorzeit, stimmt auch im Replay).
    var lastPoint: Date?
    var maxLean: Double = 0
    var maxG: Double = 0
    var turns = 0
    var jumps = 0
    var longestAirtime: Double = 0
    /// Letzter Sprung (Flugzeit, Zeitpunkt).
    var lastJump: (airtime: Double, time: Date)?

    var hasData: Bool { lastMotion != nil }

    /// Aktuelle Werte gelten nur, solange die Bewegungssensoren laufen; im Lift und in Pausen
    /// (Sensoren aus) zeigt die Anzeige „–“.
    func isCurrent(maxAge: TimeInterval = 5) -> Bool {
        guard let lastMotion, let lastPoint else { return false }
        return lastPoint.timeIntervalSince(lastMotion) <= maxAge
    }

    init() {}

    init(points: [TrackPoint], tuning: MotionTuning = .standard) {
        for p in points { add(p, tuning: tuning) }
    }

    mutating func add(_ p: TrackPoint, tuning: MotionTuning = .standard) {
        lastPoint = p.timestamp
        guard let m = p.motion else { return }
        lastMotion = p.timestamp
        currentLean = MotionTechnique.lean(of: p, tuning: tuning)
        currentRadius = m.radius
        currentG = m.maxG
        if let lean = currentLean { maxLean = max(maxLean, abs(lean)) }
        // Kurven nur in Fahrt zählen (wie die Auswertung je Abfahrt)
        if p.speed >= tuning.minLeanSpeed { turns += m.turnSwitches }
        maxG = max(maxG, m.maxG)
        if m.airtime > 0 {
            jumps += 1
            longestAirtime = max(longestAirtime, m.airtime)
            lastJump = (m.airtime, p.timestamp)
        }
    }

    static func == (a: LiveTechnique, b: LiveTechnique) -> Bool {
        a.currentLean == b.currentLean && a.currentG == b.currentG && a.currentRadius == b.currentRadius
            && a.lastMotion == b.lastMotion
            && a.lastPoint == b.lastPoint
            && a.maxLean == b.maxLean && a.maxG == b.maxG && a.turns == b.turns && a.jumps == b.jumps
            && a.longestAirtime == b.longestAirtime && a.lastJump?.time == b.lastJump?.time
    }
}
