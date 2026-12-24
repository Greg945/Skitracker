import Foundation

/// Verwirft unbrauchbare GPS-Punkte: schlechte Genauigkeit, Zeitsprünge rückwärts,
/// physikalisch unmögliche Sprünge.
nonisolated struct LocationFilter: Codable, Hashable, Sendable {
    enum Rejection: String, Sendable { case accuracy, outOfOrder, duplicate, jump }

    private(set) var lastAccepted: LocationReading?
    private(set) var rejectedCount = 0

    mutating func accept(_ r: LocationReading, tuning: TrackingTuning) -> Rejection? {
        let rejection = check(r, tuning: tuning)
        if rejection == nil { lastAccepted = r } else { rejectedCount += 1 }
        return rejection
    }

    private func check(_ r: LocationReading, tuning: TrackingTuning) -> Rejection? {
        guard r.horizontalAccuracy >= 0, r.horizontalAccuracy <= tuning.maxHorizontalAccuracy,
              r.coordinate.isValid else { return .accuracy }
        guard let last = lastAccepted else { return nil }
        let dt = r.timestamp.timeIntervalSince(last.timestamp)
        if dt < 0 { return .outOfOrder }
        if dt == 0 { return .duplicate }
        // Sprung: Strecke abzüglich beider Messungenauigkeiten schneller als möglich.
        let d = GeoMath.distance(last.coordinate, r.coordinate)
        let slack = r.horizontalAccuracy + last.horizontalAccuracy
        if max(0, d - slack) / dt > tuning.maxPlausibleSpeed { return .jump }
        return nil
    }
}

/// Zählt Höhenmeter bergauf/bergab mit Hysterese, damit Rauschen nicht mitgezählt wird.
nonisolated struct ElevationCounter: Codable, Hashable, Sendable {
    private(set) var ascent: Double = 0
    private(set) var descent: Double = 0
    private var anchor: Double?

    mutating func add(_ altitude: Double, hysteresis: Double) {
        guard let a = anchor else { anchor = altitude; return }
        let delta = altitude - a
        if delta >= hysteresis {
            ascent += delta; anchor = altitude
        } else if delta <= -hysteresis {
            descent -= delta; anchor = altitude
        }
    }

    /// Neuer Bezug (anderer Höhenverlauf, z. B. Wechsel Barometer ↔ GPS): Summen bleiben, der nächste
    /// Wert ist der neue Anker.
    mutating func rebase() { anchor = nil }
}

/// Glättet die Geschwindigkeit und bestimmt eine robuste Höchstgeschwindigkeit:
/// Ein Wert zählt erst, wenn er über mehrere Punkte hintereinander erreicht wurde.
nonisolated struct SpeedEstimator: Codable, Hashable, Sendable {
    private(set) var current: Double = 0
    private(set) var maxSpeed: Double = 0
    private var recent: [Double] = []
    /// Ob es in dieser Aufnahme schon verlässliches Doppler-Tempo gab. Optional, damit ältere gespeicherte Zustände
    /// lesbar bleiben.
    private var hasDoppler: Bool?

    /// `isDoppler` false: Tempo aus GPS-Positionen. Es zählt nur dann fürs Höchsttempo, wenn das Handy (noch) gar kein
    /// verlässliches Tempo liefert, denn Positionsfehler sehen wie Tempospitzen aus.
    mutating func add(rawSpeed: Double, tuning: TrackingTuning, isDoppler: Bool = true) {
        let v = max(0, rawSpeed)
        current = current == 0 ? v : current + tuning.speedSmoothing * (v - current)
        if isDoppler, hasDoppler != true {
            hasDoppler = true
            maxSpeed = 0
            recent.removeAll()
        }
        if !isDoppler, hasDoppler == true {
            recent.removeAll()
            return
        }
        recent.append(v)
        if recent.count > tuning.maxSpeedConsecutiveSamples { recent.removeFirst() }
        if recent.count == tuning.maxSpeedConsecutiveSamples, let sustained = recent.min() {
            maxSpeed = max(maxSpeed, sustained)
        }
    }

    /// Nach einer Lücke zählt der alte Wert nicht mehr für die Glättung.
    mutating func restartSmoothing() { current = 0 }

    mutating func resetCurrent() {
        current = 0
        recent.removeAll()
    }
}
