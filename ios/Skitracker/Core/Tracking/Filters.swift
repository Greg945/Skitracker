import Foundation

/// Verwirft unbrauchbare GPS-Punkte: schlechte Genauigkeit, Zeitsprünge rückwärts,
/// physikalisch unmögliche Sprünge.
nonisolated struct LocationFilter: Codable, Hashable, Sendable {
    enum Rejection: String, Sendable { case accuracy, outOfOrder, duplicate, jump }

    private(set) var lastAccepted: LocationReading?
    private(set) var rejectedCount = 0
    /// Letzter Punkt nach einem Sprung und wie viele davon schon zueinander passen. Ohne diesen Rückweg würde ein einziger
    /// falscher Ort, der durchrutscht, alle richtigen danach als Sprung verwerfen. Optional, damit ältere gespeicherte
    /// Zustände lesbar bleiben (auch `movedAfterJump`).
    private var jumpCandidate: LocationReading?
    private var jumpCount: Int?
    /// Der zuletzt angenommene Punkt liegt nach einem bestätigten Sprung woanders: Die Strecke dorthin ist keine Fahrt.
    private(set) var movedAfterJump: Bool?
    private var jumpSince: Date?
    /// Angenommene Punkte seit dem letzten Sprung: Je mehr, desto sicherer ist der Ort.
    private var steadyFixes: Int?
    /// Letzter gut belegter Ort vor einem bestätigten Sprung.
    private var beforeJump: LocationReading?
    /// Kleine Ortssprünge in Folge (`isHop`).
    private var hops: Int?

    mutating func accept(_ r: LocationReading, tuning: TrackingTuning) -> Rejection? {
        guard let rejection = check(r, tuning: tuning) else {
            if let last = lastAccepted, (hops ?? 0) < tuning.maxHops, Self.isHop(from: last, to: r, tuning: tuning) {
                hops = (hops ?? 0) + 1
                rejectedCount += 1
                return .jump
            }
            // War der neue Ort eben noch ein Sprung und liegt nur durch das Warten im Möglichen, ist es trotzdem keine Fahrt
            let waited = jumpCandidate.map { r.timestamp > $0.timestamp && !Self.isJump(from: $0, to: r, tuning: tuning) } ?? false
            return take(r, afterJump: waited)
        }
        if rejection == .jump {
            let fits = jumpCandidate.map { r.timestamp > $0.timestamp && !Self.isJump(from: $0, to: r, tuning: tuning) } ?? false
            let count = fits ? (jumpCount ?? 0) + 1 : 1
            let since = fits ? jumpSince ?? r.timestamp : r.timestamp
            if let old = beforeJump, r.timestamp.timeIntervalSince(old.timestamp) <= tuning.jumpReturnTime,
               !Self.isJump(from: old, to: r, tuning: tuning) {
                beforeJump = nil
                return take(r, afterJump: true)
            }
            let established = (steadyFixes ?? 0) >= tuning.establishedFixes
            if count >= tuning.jumpConfirmations, !established || r.timestamp.timeIntervalSince(since) >= tuning.jumpConfirmTime {
                beforeJump = established ? lastAccepted : nil
                return take(r, afterJump: true)
            }
            jumpSince = since
            jumpCandidate = r
            jumpCount = count
        }
        rejectedCount += 1
        return rejection
    }

    private mutating func take(_ r: LocationReading, afterJump: Bool) -> Rejection? {
        lastAccepted = r
        jumpCandidate = nil
        jumpCount = nil
        jumpSince = nil
        hops = nil
        steadyFixes = afterJump ? 1 : (steadyFixes ?? 0) + 1
        movedAfterJump = afterJump
        return nil
    }

    /// Strecke abzüglich beider Messungenauigkeiten schneller als möglich.
    private static func isJump(from a: LocationReading, to b: LocationReading, tuning: TrackingTuning) -> Bool {
        let d = GeoMath.distance(a.coordinate, b.coordinate) - a.horizontalAccuracy - b.horizontalAccuracy
        return max(0, d) / b.timestamp.timeIntervalSince(a.timestamp) > tuning.maxPlausibleSpeed
    }

    /// Der Ort springt viel weiter, als das Tempo an beiden Enden hergibt (einzelner Zacken, noch unter `maxPlausibleSpeed`).
    private static func isHop(from a: LocationReading, to b: LocationReading, tuning: TrackingTuning) -> Bool {
        let dt = b.timestamp.timeIntervalSince(a.timestamp)
        guard dt <= tuning.hopMaxStep, let v0 = reliableSpeed(a, tuning: tuning), let v1 = reliableSpeed(b, tuning: tuning) else { return false }
        let d = GeoMath.distance(a.coordinate, b.coordinate) - a.horizontalAccuracy - b.horizontalAccuracy
        return d > tuning.hopSpeedFactor * max(v0, v1) * dt + tuning.hopMargin
    }

    private static func reliableSpeed(_ r: LocationReading, tuning: TrackingTuning) -> Double? {
        guard let v = r.speed, v >= 0, let accuracy = r.speedAccuracy, accuracy >= 0, accuracy <= tuning.maxSpeedAccuracy else { return nil }
        return v
    }

    private func check(_ r: LocationReading, tuning: TrackingTuning) -> Rejection? {
        guard r.horizontalAccuracy >= 0, r.coordinate.isValid,
              r.horizontalAccuracy <= tuning.maxHorizontalAccuracy || isUsableCoarse(r, tuning: tuning) else { return .accuracy }
        guard let last = lastAccepted else { return nil }
        let dt = r.timestamp.timeIntervalSince(last.timestamp)
        if dt < 0 { return .outOfOrder }
        if dt == 0 { return .duplicate }
        return Self.isJump(from: last, to: r, tuning: tuning) ? .jump : nil
    }
}

private nonisolated extension LocationFilter {
    /// Grob, aber besser als nichts. Orte aus WLAN und Mobilfunk haben kein Tempo: Sie sprängen in der Hütte hin und her.
    func isUsableCoarse(_ r: LocationReading, tuning: TrackingTuning) -> Bool {
        guard r.horizontalAccuracy <= tuning.maxCoarseAccuracy, let speed = r.speed, speed >= 0,
              let accuracy = r.speedAccuracy, accuracy >= 0, accuracy <= tuning.maxSpeedAccuracy else { return false }
        return lastAccepted.map { r.timestamp.timeIntervalSince($0.timestamp) >= tuning.coarseAfter } ?? true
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

/// Glättet die Geschwindigkeit nach ihrer gemeldeten Genauigkeit (Kalman-Filter mit einer Größe): Gute Messungen zeigt der
/// Tacho sofort, ungenaue mittelt er. Und bestimmt eine robuste Höchstgeschwindigkeit:
/// Ein Wert zählt erst, wenn er über mehrere Punkte hintereinander erreicht wurde.
nonisolated struct SpeedEstimator: Codable, Hashable, Sendable {
    private(set) var current: Double = 0
    private(set) var maxSpeed: Double = 0
    private var recent: [Double] = []
    /// Ob es in dieser Aufnahme schon verlässliches Doppler-Tempo gab. Optional, damit ältere gespeicherte Zustände
    /// lesbar bleiben.
    private var hasDoppler: Bool?
    /// Unsicherheit von `current` (m²/s²) und Zeit der letzten Messung; optional aus demselben Grund.
    private var variance: Double?
    private var lastTime: Date?

    /// `isDoppler` false: Tempo aus GPS-Positionen. Es zählt nur dann fürs Höchsttempo, wenn das Handy (noch) gar kein
    /// verlässliches Tempo liefert, denn Positionsfehler sehen wie Tempospitzen aus.
    mutating func add(rawSpeed: Double, accuracy: Double, at time: Date, tuning: TrackingTuning, isDoppler: Bool = true) {
        let v = max(0, rawSpeed)
        let noise = pow(max(accuracy, 0.3), 2)
        if let old = variance, let last = lastTime {
            let predicted = old + pow(tuning.speedProcessNoise, 2) * max(0, time.timeIntervalSince(last))
            let gain = predicted / (predicted + noise)
            current += gain * (v - current)
            variance = (1 - gain) * predicted
        } else {
            current = v
            variance = noise
        }
        lastTime = time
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
    mutating func restartSmoothing() { variance = nil }

    mutating func resetCurrent() {
        current = 0
        variance = nil
        recent.removeAll()
    }
}
