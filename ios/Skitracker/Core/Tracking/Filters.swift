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

/// Fusioniert Barometer (genau, aber relativ und driftend) mit einer absoluten Höhe.
///
/// Quelle für die absolute Höhe, beste zuerst:
/// 1. Absolute Höhe des iPhones (`CMAltimeter`, Apple fusioniert Barometer und GPS): ruhig, ±5–10 m.
/// 2. GPS-Höhe: absolut, aber zappelig (±10–30 m), nur mit guter `verticalAccuracy`.
/// Das Barometer liefert die feinen Änderungen (Höhenmeter), die absolute Quelle zieht nur langsam
/// den Versatz nach (Drift, Wetter). Ohne Barometer (Simulator) wird die absolute Höhe geglättet.
nonisolated struct AltitudeFusion: Codable, Hashable, Sendable {
    /// Absolute Höhe = Barometer relativ + offset.
    private(set) var offset: Double?
    private(set) var lastBarometer: Double?
    private(set) var gpsOnlyEstimate: Double?
    private(set) var hasBarometer = false
    /// Zeit der letzten brauchbaren absoluten Höhe des iPhones (optional: ältere Zustände ohne Feld).
    private(set) var lastAbsoluteTime: Date?
    /// Ob der Versatz schon aus der absoluten Höhe stammt (sonst aus GPS: beim ersten
    /// absoluten Wert direkt übernehmen statt langsam hinzuziehen).
    private(set) var offsetFromAbsolute: Bool?

    var altitude: Double? {
        if hasBarometer, let rel = lastBarometer, let offset { return rel + offset }
        return gpsOnlyEstimate
    }

    mutating func addBarometer(_ relative: Double) {
        hasBarometer = true
        lastBarometer = relative
        if offset == nil, let abs = gpsOnlyEstimate { offset = abs - relative }
    }

    mutating func addAbsolute(_ r: AbsoluteAltitudeReading, tuning: TrackingTuning) {
        guard r.accuracy >= 0, r.accuracy <= tuning.maxAbsoluteAltitudeAccuracy, r.altitude.isFinite else { return }
        let first = lastAbsoluteTime == nil
        lastAbsoluteTime = r.timestamp
        let gain = tuning.absoluteAltitudeCorrectionGain
        if let current = gpsOnlyEstimate, !first {
            gpsOnlyEstimate = current + gain * 4 * (r.altitude - current)
        } else {
            gpsOnlyEstimate = r.altitude
        }
        guard hasBarometer, let rel = lastBarometer else { return }
        let target = r.altitude - rel
        if let current = offset, offsetFromAbsolute == true {
            offset = current + gain * (target - current)
        } else {
            offset = target
            offsetFromAbsolute = true
        }
    }

    mutating func addGPS(altitude: Double?, verticalAccuracy: Double?, at time: Date, tuning: TrackingTuning) {
        guard let altitude else { return }
        // Die absolute Höhe des iPhones ist besser: dann GPS-Höhe nicht mehr einmischen.
        if let t = lastAbsoluteTime, abs(time.timeIntervalSince(t)) <= tuning.absoluteAltitudeHold { return }
        let reliable = (verticalAccuracy ?? .infinity) <= tuning.maxVerticalAccuracy
        // GPS-only-Schätzung (gleitender Mittelwert)
        if let current = gpsOnlyEstimate {
            if reliable { gpsOnlyEstimate = current + 0.2 * (altitude - current) }
        } else {
            gpsOnlyEstimate = altitude
        }
        // Barometer-Offset langsam zur GPS-Höhe ziehen (gleicht Drift und Startwert aus)
        guard hasBarometer, let rel = lastBarometer else { return }
        let target = altitude - rel
        if let current = offset {
            if reliable { offset = current + tuning.altitudeGPSCorrectionGain * (target - current) }
        } else {
            offset = target
        }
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
}

/// Glättet die Geschwindigkeit und bestimmt eine robuste Höchstgeschwindigkeit:
/// Ein Wert zählt erst, wenn er über mehrere Punkte hintereinander erreicht wurde.
nonisolated struct SpeedEstimator: Codable, Hashable, Sendable {
    private(set) var current: Double = 0
    private(set) var maxSpeed: Double = 0
    private var recent: [Double] = []

    mutating func add(rawSpeed: Double, tuning: TrackingTuning) {
        let v = max(0, rawSpeed)
        current = current == 0 ? v : current + tuning.speedSmoothing * (v - current)
        recent.append(v)
        if recent.count > tuning.maxSpeedConsecutiveSamples { recent.removeFirst() }
        if recent.count == tuning.maxSpeedConsecutiveSamples, let sustained = recent.min() {
            maxSpeed = max(maxSpeed, sustained)
        }
    }

    mutating func resetCurrent() {
        current = 0
        recent.removeAll()
    }
}
