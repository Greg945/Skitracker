import Foundation

/// Sturz-Hinweis (PLAN Phase 7): erkennt aus dem GPS ein abruptes Anhalten aus schneller Fahrt,
/// nach dem man liegen bleibt. Dann fragt die App „Alles in Ordnung?“.
///
/// Bewusst vorsichtig, damit normale Stopps nicht auslösen: Es braucht hohes Tempo, ein sehr kurzes
/// Abbremsen, danach eine Weile praktisch keine Bewegung, und der Ort darf nicht an einer
/// Lift-Talstation liegen (dort bleibt man nach dem Abschwingen ganz normal stehen).
/// Ohne Beschleunigungssensor, damit es kaum Akku kostet. Kein automatischer Notruf.
nonisolated struct FallDetector: Sendable {
    struct Tuning: Sendable {
        /// So schnell (m/s) muss man kurz vorher gewesen sein (≈ 30 km/h).
        var fastSpeed = 8.3
        /// Von schnell auf fast 0 in höchstens so vielen Sekunden.
        var stopWithin: TimeInterval = 3
        var stillSpeed = 1.0
        /// So lange (s) praktisch keine Bewegung danach.
        var stillFor: TimeInterval = 45
        /// Bewegung im Stillstand höchstens (m vom Haltepunkt).
        var stillRadius = 15.0
        /// Kein Alarm so nah an einer Lift-Talstation (m).
        var liftBaseRadius = 120.0
        /// Nach einem Hinweis so lange (s) keinen weiteren.
        var cooldown: TimeInterval = 600
    }

    struct Alert: Hashable, Sendable, Identifiable {
        var id: Date { time }
        var time: Date
        var coordinate: GeoPoint
        /// Tempo kurz vor dem Halt, m/s.
        var speedBefore: Double
    }

    var tuning = Tuning()
    /// Talstationen der Lifte (Anfang der Liftlinie).
    var liftBases: [GeoPoint] = []

    private var recent: [(Date, Double)] = []
    private var candidate: (time: Date, at: GeoPoint, speed: Double)?
    private var lastAlert: Date?

    init(tuning: Tuning = Tuning(), liftBases: [GeoPoint] = []) {
        self.tuning = tuning
        self.liftBases = liftBases
    }

    init(resort: Resort?, tuning: Tuning = Tuning()) {
        self.init(tuning: tuning, liftBases: resort?.lifts.compactMap(\.line.first) ?? [])
    }

    /// Verarbeitet eine GPS-Messung; gibt einen Hinweis zurück, wenn ein Sturz wahrscheinlich ist.
    mutating func process(_ r: LocationReading) -> Alert? {
        guard r.horizontalAccuracy <= 30, let v = r.speed, v >= 0 else { return nil }
        let t = r.timestamp
        recent.append((t, v))
        recent.removeAll { t.timeIntervalSince($0.0) > tuning.stopWithin + 1 }

        if let c = candidate {
            if GeoMath.distance(c.at, r.coordinate) > tuning.stillRadius || v > tuning.stillSpeed * 2 {
                candidate = nil   // wieder unterwegs: kein Sturz
            } else if t.timeIntervalSince(c.time) >= tuning.stillFor {
                candidate = nil
                lastAlert = t
                return Alert(time: c.time, coordinate: c.at, speedBefore: c.speed)
            }
            return nil
        }
        if let last = lastAlert, t.timeIntervalSince(last) < tuning.cooldown { return nil }
        guard v <= tuning.stillSpeed,
              let fast = recent.filter({ t.timeIntervalSince($0.0) <= tuning.stopWithin }).map(\.1).max(),
              fast >= tuning.fastSpeed else { return nil }
        guard !liftBases.contains(where: { GeoMath.distance($0, r.coordinate) < tuning.liftBaseRadius }) else { return nil }
        candidate = (t, r.coordinate, fast)
        return nil
    }
}

/// Notrufnummern für die Hinweis-Ansicht (Ischgl in Österreich, Samnaun in der Schweiz).
nonisolated enum EmergencyNumbers {
    static let all: [(title: String, number: String)] = [
        ("Euronotruf", "112"),
        ("Bergrettung Österreich", "140"),
        ("Rega Schweiz", "1414"),
    ]
}
