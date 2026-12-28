import Foundation

/// Vergleicht das Doppler-Tempo mit dem Weg zwischen den Orten der letzten Sekunden. `SpeedGate` erkennt nur Sprünge: Bleibt ein
/// falsches Tempo ein paar Sekunden stehen oder steigt es langsam an, würde es zum Rekord. Verworfen wird nur, was sicher nicht
/// passt; ohne genügend Orte (Lücke, gedrosseltes oder stehendes GPS) zählt das Tempo.
nonisolated struct DopplerCheck: Codable, Hashable, Sendable {
    struct Sample: Codable, Hashable, Sendable {
        var time: Date
        var coordinate: GeoPoint
        var accuracy: Double
        var speed: Double
    }

    private var recent: [Sample] = []
    private(set) var rejectedCount = 0

    mutating func reset() { recent = [] }

    mutating func accepts(_ s: Sample, tuning: TrackingTuning) -> Bool {
        if let last = recent.last, s.time <= last.time || s.time.timeIntervalSince(last.time) > tuning.dopplerCheckMaxStep { recent = [] }
        recent.append(s)
        recent.removeAll { s.time.timeIntervalSince($0.time) > tuning.dopplerCheckWindow }
        let ok = s.speed <= tuning.maxPlausibleSpeed && matchesPositions(s, tuning: tuning)
        if !ok { rejectedCount += 1 }
        return ok
    }

    private func matchesPositions(_ s: Sample, tuning: TrackingTuning) -> Bool {
        guard let first = recent.first else { return true }
        let duration = s.time.timeIntervalSince(first.time)
        guard duration > 0 else { return true }
        var way = 0.0, driven = 0.0
        for (a, b) in zip(recent, recent.dropFirst()) {
            let step = GeoMath.distance(a.coordinate, b.coordinate)
            if step < 0.01 { return true }   // der Empfänger wiederholt den alten Ort, der sagt nichts über das Tempo
            way += step
            driven += (a.speed + b.speed) / 2 * b.time.timeIntervalSince(a.time)
        }
        let accuracy = VerticalEstimator.median(recent.map(\.accuracy))
        let allowed = way / duration + max(tuning.dopplerCheckTolerance, 2 * accuracy / duration)
        // Beides muss zu schnell sein: der Mittelwert (sonst reicht ein kurzer Versatz) und der neue Wert (sonst träfe es
        // nach dem Fehler noch die ersten richtigen Werte)
        return s.speed <= allowed || driven / duration <= allowed
    }
}
