import Foundation

/// Sturz-Hinweis (PLAN Phase 7): erkennt aus dem GPS ein abruptes Anhalten aus schneller Fahrt,
/// nach dem man liegen bleibt. Dann fragt die App „Alles in Ordnung?“.
///
/// Bewusst vorsichtig, damit normale Stopps nicht auslösen: Es braucht hohes Tempo, ein sehr kurzes
/// Abbremsen, danach eine Weile praktisch keine Bewegung, und der Ort darf nicht an einer
/// Lift-Talstation liegen (dort bleibt man nach dem Abschwingen ganz normal stehen).
/// Grundsätzlich ohne Beschleunigungssensor, damit es kaum Akku kostet. Laufen die Bewegungssensoren
/// mit (Profil „Präzise“), muss zusätzlich ein Stoß um den Halt herum messbar sein: Ein bewusstes
/// Abschwingen ist weich, ein Sturz nicht. Kein automatischer Notruf.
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
        /// Erst so viele Messungen in Folge mit Bewegung gelten als Weiterfahren. Im Liegen schirmt der Körper das GPS ab, und
        /// einzelne Werte springen.
        var movingFixes = 3
        /// Orte bis zu dieser Genauigkeit (m) gelten als genau. Gröbere zählen bis zum zweiten Wert, wenn ihr Tempo verlässlich ist (m/s): Wer
        /// auf dem iPhone liegt, schirmt das GPS ab.
        var fineAccuracy = 30.0
        var coarseAccuracy = 60.0
        var maxSpeedAccuracy = 2.0
        /// Kommt so lange (s) gar kein Ort, läuft die Zeit mit dem Barometer weiter. Ändert sich die Höhe um mehr (m), wird gefahren.
        var fixTimeout: TimeInterval = 10
        var maxAltitudeChange = 8.0
        /// Kein Alarm so nah an einer Lift-Talstation (m).
        var liftBaseRadius = 120.0
        /// Nach einem Hinweis so lange (s) keinen weiteren.
        var cooldown: TimeInterval = 600
        /// Mit Bewegungssensoren: so stark (g, ohne Schwerkraft) muss der Stoß beim Halt sein.
        /// DEVICE-VERIFY: Stöße beim normalen Fahren und bei echten Stürzen messen (Rohdaten).
        var minImpact = 1.5
        /// Wer danach so weit weg (m) und so lange (s) so schnell (m/s) fährt, dem geht es gut: Hinweis zurücknehmen.
        var recoveredDistance = 100.0
        var recoveredSpeed = 4.0
        var recoveredFor: TimeInterval = 5
        /// Zeitfenster (s) um den Halt, in dem der Stoß liegen muss.
        var impactWindow: TimeInterval = 5
    }

    struct Alert: Hashable, Codable, Sendable, Identifiable {
        var id: Date { time }
        var time: Date
        var coordinate: GeoPoint
        /// Tempo kurz vor dem Halt, m/s.
        var speedBefore: Double

        /// Wo die Person jetzt ist: der letzte Ort, wenn er genau und neuer ist (sie kann ein Stück gegangen sein), sonst die Sturzstelle.
        func place(latest: LocationReading?) -> GeoPoint {
            guard let latest, latest.timestamp > time, (0...Self.preciseEnough).contains(latest.horizontalAccuracy) else { return coordinate }
            return latest.coordinate
        }

        /// Gröbere Orte (m) helfen beim Suchen weniger als die Sturzstelle.
        static let preciseEnough = 30.0
    }

    /// Offener Hinweis eines laufenden Tages, damit er einen Neustart der App übersteht.
    struct OpenAlert: Codable, Equatable, Sendable {
        var dayID: UUID
        var alert: Alert
        /// Seit wann er ohne Antwort offen ist.
        var raised: Date
    }

    var tuning = Tuning()
    /// Talstationen der Lifte (Anfang der Liftlinie).
    var liftBases: [GeoPoint] = []

    private var recent: [(Date, Double)] = []
    private var candidate: (time: Date, at: GeoPoint, speed: Double)?
    private var lastFix: Date?
    /// Barometer-Höhe beim ersten Wert nach dem Halt.
    private var altitudeAtStop: Double?
    /// Messungen mit Bewegung in Folge seit dem Halt.
    private var moved = 0
    private var lastAlert: Date?
    /// Seit wann nach einem Hinweis wieder gefahren wird.
    private var ridingSince: Date?
    /// (Zeit, stärkster Stoß in g) der Bewegungssensoren, letzte Minuten.
    private var impacts: [(Date, Double)] = []

    init(tuning: Tuning = Tuning(), liftBases: [GeoPoint] = []) {
        self.tuning = tuning
        self.liftBases = liftBases
    }

    init(resort: Resort?, tuning: Tuning = Tuning()) {
        self.init(tuning: tuning, liftBases: resort?.lifts.compactMap(\.line.first) ?? [])
    }

    /// Merkt sich die Stöße der Bewegungssensoren (nur wenn sie laufen).
    mutating func noteMotion(_ m: MotionReading) {
        impacts.append((m.timestamp, m.peakAcceleration))
        impacts.removeAll { m.timestamp.timeIntervalSince($0.0) > tuning.stillFor + tuning.impactWindow * 4 }
    }

    /// Ob die Bewegungssensoren einen Sturz bestätigen. Ohne Daten um den Halt: nicht prüfbar, also ja.
    private func impactConfirms(around time: Date) -> Bool {
        let from = time.addingTimeInterval(-tuning.stopWithin - tuning.impactWindow)
        let to = time.addingTimeInterval(tuning.impactWindow)
        let window = impacts.filter { $0.0 >= from && $0.0 <= to }
        guard !window.isEmpty else { return true }
        return window.contains { $0.1 >= tuning.minImpact }
    }

    /// Fährt nach dem Hinweis `alert` wieder jemand weiter? Dann war es kein Sturz, oder er ist glimpflich ausgegangen.
    mutating func hasRecovered(from alert: Alert, _ r: LocationReading) -> Bool {
        guard isUsable(r), let v = r.speed, v >= tuning.recoveredSpeed,
              GeoMath.distance(alert.coordinate, r.coordinate) - max(0, r.horizontalAccuracy - tuning.fineAccuracy) >= tuning.recoveredDistance else { ridingSince = nil; return false }
        let since = ridingSince ?? r.timestamp
        ridingSince = since
        guard r.timestamp.timeIntervalSince(since) >= tuning.recoveredFor else { return false }
        ridingSince = nil
        return true
    }

    /// Genau genug für Tempo und Ort, auch bei schlechtem Empfang.
    func isUsable(_ r: LocationReading) -> Bool {
        r.horizontalAccuracy >= 0 && (r.horizontalAccuracy <= tuning.fineAccuracy
            || (r.horizontalAccuracy <= tuning.coarseAccuracy && (r.speedAccuracy ?? .infinity) <= tuning.maxSpeedAccuracy))
    }

    /// Verarbeitet eine GPS-Messung; gibt einen Hinweis zurück, wenn ein Sturz wahrscheinlich ist.
    mutating func process(_ r: LocationReading) -> Alert? {
        let t = r.timestamp
        if let c = candidate {
            // Unbrauchbare Orte sagen nichts, auch nicht, dass sich jemand bewegt
            guard r.horizontalAccuracy >= 0, r.horizontalAccuracy <= tuning.coarseAccuracy else { return nil }
            lastFix = t
            let isFine = r.horizontalAccuracy <= tuning.fineAccuracy
            let radius = tuning.stillRadius + (isFine ? 0 : r.horizontalAccuracy)
            if GeoMath.distance(c.at, r.coordinate) > radius || (isFine && (r.speed ?? 0) > tuning.stillSpeed * 2) {
                moved += 1
                if moved >= tuning.movingFixes { drop() }   // wieder unterwegs: kein Sturz
                return nil
            }
            moved = 0
            return finish(c, at: t)
        }
        guard isUsable(r), let v = r.speed, v >= 0 else { return nil }
        recent.append((t, v))
        recent.removeAll { t.timeIntervalSince($0.0) > tuning.stopWithin + 1 }
        if let last = lastAlert, t.timeIntervalSince(last) < tuning.cooldown { return nil }
        guard v <= tuning.stillSpeed,
              let fast = recent.filter({ t.timeIntervalSince($0.0) <= tuning.stopWithin }).map(\.1).max(),
              fast >= tuning.fastSpeed + (r.horizontalAccuracy <= tuning.fineAccuracy ? 0 : 2 * (r.speedAccuracy ?? 0)) else { return nil }
        let nearLift = tuning.liftBaseRadius + max(0, r.horizontalAccuracy - tuning.fineAccuracy)
        guard !liftBases.contains(where: { GeoMath.distance($0, r.coordinate) < nearLift }) else { return nil }
        candidate = (t, r.coordinate, fast)
        lastFix = t
        altitudeAtStop = nil
        moved = 0
        return nil
    }

    /// Das Barometer läuft auch ohne GPS weiter: Liegt jemand auf dem iPhone, kommt oft gar kein Ort mehr.
    mutating func process(_ r: AltitudeReading) -> Alert? {
        guard let c = candidate else { return nil }
        let start = altitudeAtStop ?? r.relativeAltitude
        altitudeAtStop = start
        if abs(r.relativeAltitude - start) > tuning.maxAltitudeChange { drop(); return nil }
        // Kommen Orte, entscheiden sie. War der letzte schon in Bewegung, eher nicht liegen geblieben.
        guard moved == 0, r.timestamp.timeIntervalSince(lastFix ?? c.time) >= tuning.fixTimeout else { return nil }
        return finish(c, at: r.timestamp)
    }

    private mutating func finish(_ c: (time: Date, at: GeoPoint, speed: Double), at t: Date) -> Alert? {
        guard t.timeIntervalSince(c.time) >= tuning.stillFor else { return nil }
        drop()
        guard impactConfirms(around: c.time) else { return nil }
        lastAlert = t
        return Alert(time: c.time, coordinate: c.at, speedBefore: c.speed)
    }

    private mutating func drop() {
        candidate = nil
        altitudeAtStop = nil
        moved = 0
    }
}
