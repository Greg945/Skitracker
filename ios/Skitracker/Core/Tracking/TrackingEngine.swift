import Foundation

/// Kennzahlen eines Skitags (bzw. später einer Abfahrt).
nonisolated struct TrackingMetrics: Codable, Hashable, Sendable {
    var startDate: Date?
    var lastDate: Date?
    /// Strecke in Bewegung, m.
    var distance: Double = 0
    /// Zeit in Bewegung, s.
    var movingTime: TimeInterval = 0
    var currentSpeed: Double = 0
    var maxSpeed: Double = 0
    var ascent: Double = 0
    var descent: Double = 0
    var currentAltitude: Double?
    var maxAltitude: Double?
    var minAltitude: Double?
    /// Woher die Höhe gerade kommt und die letzte Steigung k Barometer/GPS (KORREKTUR2 1.4).
    var altitudeSource: AltitudeSource?
    var barometerSlope: Double?
    var pointCount = 0
    var rejectedCount = 0

    /// Gesamtdauer vom ersten bis zum letzten Messwert.
    var elapsed: TimeInterval {
        guard let s = startDate, let e = lastDate else { return 0 }
        return max(0, e.timeIntervalSince(s))
    }

    /// Durchschnitt in Bewegung, m/s (Pausen zählen nicht).
    var averageMovingSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }
}

/// Wertet Sensorereignisse aus. Reiner Wert-Typ ohne Apple-Frameworks: deterministisch,
/// in Tests synchron prüfbar und als Ganzes speicherbar (Wiederaufnahme nach Neustart).
///
/// Neue Auswertungen (Segmentierung, Pisten-Zuordnung) kommen als weitere Stufen dazu.
nonisolated struct TrackingEngine: Codable, Hashable, Sendable {
    var tuning: TrackingTuning
    /// Gemeldete Genauigkeit der letzten GPS-Höhe, m. Optional, damit ältere gespeicherte Zustände lesbar bleiben.
    private var lastVerticalAccuracy: Double?
    /// Mindestabstand der GPS-Punkte laut Akku-Steuerung (Lift, Pause), m: So selten kommen sie auch bei gutem Signal.
    var gpsDistanceFilter: Double?
    private(set) var metrics = TrackingMetrics()

    private var filter = LocationFilter()
    /// Höhe (KORREKTUR2 1.1). Optional, damit ältere gespeicherte Zustände (mit `AltitudeFusion`) lesbar
    /// bleiben; dann beginnt die Höhenschätzung neu.
    private var vertical: VerticalEstimator?
    /// Stand von `vertical.modeChanges`, für den der Höhenmeter-Zähler gilt.
    private var elevationModeChanges: Int?
    private var elevation = ElevationCounter()
    private var speed = SpeedEstimator()
    private var lastPoint: TrackPoint?
    private var lastDopplerSpeed: Double?
    /// Strecke gegen die Luftlinie. Optional, damit ältere gespeicherte Zustände lesbar bleiben.
    private var distanceCheck: DistanceCheck?
    /// Verwirft unmögliche Tempo-Sprünge. Optional, damit ältere gespeicherte Zustände lesbar bleiben.
    private var speedGate: SpeedGate?
    /// Verwirft Tempo, das nicht zum Weg zwischen den Orten passt. Optional wie `speedGate`.
    private var dopplerCheck: DopplerCheck?
    /// Positionen der letzten `positionSpeedWindow` Sekunden, für das Tempo ohne Doppler. Optional wie die folgenden
    /// Felder, damit ältere gespeicherte Zustände lesbar bleiben.
    private var recentPositions: [TimedPosition]?
    /// Ob höchster und tiefster Punkt schon aus einer eingeschwungenen Höhe stammen.
    private var extremesSettled: Bool?
    /// Seit wann die Höhe ruhig ist (für Stand-Punkte). Optional, damit ältere gespeicherte
    /// Zustände ohne dieses Feld lesbar bleiben.
    private var stillSince: Date?
    private var stillAltitude: Double?
    /// Bewegungssensor-Werte seit dem letzten Punkt (Technik-Analyse), landen im nächsten Punkt.
    private var pendingMotion: PointMotion?
    /// Spitzen der Drehrate seit dem letzten Punkt (Zeit, Drehrate, mittlere Drehrate). Die
    /// Kurvenlage entsteht erst, wenn das Tempo zu diesen Zeitpunkten bekannt ist (FUSION_PLAN 6.1).
    /// Optional, damit ältere gespeicherte Zustände lesbar bleiben.
    private var pendingYaw: [YawPeak]?
    /// Letztes ungeglättetes Tempo (Doppler, sonst Strecke/Zeit) mit Zeit.
    private var lastRawSpeed: TimedSpeed?
    /// Verhältnis Bahn-/iPhone-Drehrate je fusionierter Abfahrt des Tages (FUSION_PLAN 10, Nacharbeit 2).
    /// Optional, damit ältere gespeicherte Zustände lesbar bleiben.
    private var bodyTurnRatios: [Double]?

    /// Faktor für die Drehrate des iPhones in der Live-Kurvenlage: Median der Abfahrten des Tages,
    /// begrenzt (`MotionTuning`); 1 ohne fusionierte Abfahrt.
    var bodyTurnRatio: Double {
        guard let r = bodyTurnRatios, !r.isEmpty else { return tuning.motion.minBodyTurnRatio }
        let s = r.sorted()
        let median = s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
        return min(max(median, tuning.motion.minBodyTurnRatio), tuning.motion.maxBodyTurnRatio)
    }

    /// Neue Schätzung aus einer fusionierten Abfahrt; gilt ab dem nächsten Punkt für den Rest des Tages.
    mutating func addBodyTurnRatio(_ ratio: Double) {
        guard ratio.isFinite, ratio > 0 else { return }
        bodyTurnRatios = (bodyTurnRatios ?? []) + [ratio]
    }

    struct YawPeak: Codable, Hashable, Sendable {
        var time: Date
        var yawRate: Double
        var meanYawRate: Double?
    }

    struct TimedSpeed: Codable, Hashable, Sendable {
        var time: Date
        var speed: Double
    }

    struct TimedPosition: Codable, Hashable, Sendable {
        var time: Date
        var coordinate: GeoPoint
    }
    /// Neue Punkte seit dem letzten `drainPoints()`.
    private var pending: [TrackPoint] = []

    /// Gedrosseltes GPS (`distanceFilter`) liefert im Stand keine Punkte. Damit Pausen trotzdem im
    /// Track stehen (z. B. Umsteigen an der Mittelstation), entsteht nach so vielen Sekunden ohne
    /// GPS-Punkt ein Stand-Punkt an der letzten Position, wenn das Barometer keine Bewegung zeigt.
    /// Konstanten statt `TrackingTuning`, damit gespeicherte Engine-Zustände lesbar bleiben.
    static let heldPointInterval: TimeInterval = 20
    static let heldPointMaxAltitudeChange = 1.5

    init(tuning: TrackingTuning = .standard) {
        self.tuning = tuning
    }

    /// Verarbeitet ein Ereignis. Gibt den neuen Punkt zurück, falls einer entstanden ist.
    @discardableResult
    mutating func process(_ event: SensorEvent) -> TrackPoint? {
        if metrics.startDate == nil { metrics.startDate = event.timestamp }
        metrics.lastDate = max(metrics.lastDate ?? event.timestamp, event.timestamp)

        if case .location = event {} else { limitStaleSpeed(at: event.timestamp) }
        switch event {
        case .altitude(let r):
            let t = tuning.vertical
            updateVertical { $0.addBarometer(r.relativeAltitude, at: r.timestamp, tuning: t) }
            return holdPointIfStill(at: r.timestamp)
        case .absoluteAltitude(let r):
            guard tuning.vertical.usesBarometer else { return nil }   // beruht auf demselben Barometer
            let limit = tuning.maxAbsoluteAltitudeAccuracy
            updateVertical { $0.addAbsolute(altitude: r.altitude, accuracy: r.accuracy, at: r.timestamp, maxAccuracy: limit) }
            return nil
        case .motion(let m):
            if let yaw = m.yawRate {
                var motion = pendingMotion ?? PointMotion()
                motion.add(m)
                pendingMotion = motion
                pendingYaw = (pendingYaw ?? []) + [YawPeak(time: m.peakYawTime, yawRate: yaw, meanYawRate: m.meanYawRate)]
            }
            return nil
        case .activity, .imu:
            return nil
        case .location(let r):
            return processLocation(r)
        }
    }

    /// Nach einem Neustart der App während der Aufnahme: Das Barometer beginnt wieder bei 0.
    mutating func barometerRestarted() { vertical?.restartBarometer() }

    /// Holt die neuen Punkte zum Speichern ab.
    mutating func drainPoints() -> [TrackPoint] {
        defer { pending.removeAll(keepingCapacity: true) }
        return pending
    }

    var pendingPointCount: Int { pending.count }

    private mutating func processLocation(_ r: LocationReading) -> TrackPoint? {
        guard filter.accept(r, tuning: tuning) == nil else {
            metrics.rejectedCount = filter.rejectedCount
            return nil
        }
        let vt = tuning.vertical
        if r.altitude != nil { lastVerticalAccuracy = r.verticalAccuracy }
        updateVertical { $0.addGPS(altitude: r.altitude, verticalAccuracy: r.verticalAccuracy, speed: r.speed.flatMap { $0 >= 0 ? $0 : nil }, at: r.timestamp, tuning: vt) }
        let estimator = vertical ?? VerticalEstimator()

        // Geschwindigkeit: Doppler, wenn verlässlich; sonst aus Strecke/Zeit.
        let doppler = checkedDopplerSpeed(r)
        // Nach einem bestätigten Sprung verbindet nichts den alten mit dem neuen Ort: weder Tempo noch Strecke.
        let jumped = filter.movedAfterJump == true
        if jumped { recentPositions = nil }
        var positions = (recentPositions ?? []).filter { r.timestamp.timeIntervalSince($0.time) <= tuning.positionSpeedWindow }
        let raw = doppler ?? (jumped ? speed.current : positionSpeed(r, since: positions.first))
        positions.append(TimedPosition(time: r.timestamp, coordinate: r.coordinate))
        recentPositions = positions
        if let last = lastPoint, r.timestamp.timeIntervalSince(last.timestamp) > tuning.maxSpeedCheckGap { speed.restartSmoothing() }
        speed.add(rawSpeed: raw ?? 0, accuracy: doppler == nil ? tuning.positionSpeedAccuracy : r.speedAccuracy ?? tuning.positionSpeedAccuracy,
                  at: r.timestamp, tuning: tuning, isDoppler: doppler != nil)
        metrics.currentSpeed = speed.current
        metrics.maxSpeed = speed.maxSpeed

        let current = TimedSpeed(time: r.timestamp, speed: raw ?? 0)
        let point = TrackPoint(timestamp: r.timestamp, coordinate: r.coordinate,
                               altitude: estimator.altitude ?? r.altitude ?? 0,
                               speed: speed.current, horizontalAccuracy: r.horizontalAccuracy,
                               motion: resolveMotion(until: current),
                               altitudeSource: estimator.mode,
                               gpsAltitude: r.altitude,
                               gpsVerticalAccuracy: r.altitude == nil ? nil : r.verticalAccuracy)
        lastRawSpeed = current

        // Strecke und Bewegungszeit nur, wenn man sich wirklich bewegt (kein GPS-Zittern im Stand).
        // Mit verlässlicher Doppler-Geschwindigkeit an beiden Enden wird die Geschwindigkeit
        // integriert: Positionsrauschen macht die Strecke sonst ~10 % zu lang (Zickzack).
        let before = metrics.distance
        var check = distanceCheck ?? DistanceCheck()
        if let last = lastPoint {
            let dt = r.timestamp.timeIntervalSince(last.timestamp)
            if jumped || dt > GapDistance.shortStep { check.reset() }
            let moving = (raw ?? 0) >= tuning.stationarySpeed
            let straight = GeoMath.distance(last.coordinate, r.coordinate)
            if moving, dt > 0, dt <= tuning.maxGapForDistance {
                let driven: Double? = if let doppler, let v0 = lastDopplerSpeed { (doppler + v0) / 2 * dt }
                    else if doppler == nil, let raw { raw * dt } else { nil }
                if let driven {
                    metrics.distance += jumped ? driven : GapDistance.limited(driven: driven, straight: straight, duration: dt)
                } else if !jumped {
                    metrics.distance += straight
                }
                metrics.movingTime += dt
            } else if moving, dt > 0, !jumped {
                let way = GapDistance.afterLongGap(straight: straight, duration: dt)
                metrics.movingTime += GapDistance.movingTime(for: way, duration: dt, average: metrics.averageMovingSpeed)
                metrics.distance += way
            }
        }
        metrics.distance += check.add(time: r.timestamp, coordinate: r.coordinate, accuracy: r.horizontalAccuracy,
                                      step: metrics.distance - before)
        distanceCheck = check
        lastDopplerSpeed = doppler
        lastPoint = point
        pending.append(point)
        metrics.pointCount += 1
        return point
    }

    private mutating func holdPointIfStill(at time: Date) -> TrackPoint? {
        guard let v = vertical, let alt = v.altitude else { return nil }
        // Ohne GPS steht auch die GPS-Höhe still, z. B. im Funkloch mitten im Lift. Nur ein Fix, der selbst schon
        // stand, belegt dann eine Pause; sonst zerteilen die Stand-Punkte den Lift.
        if v.mode == .gps, v.isMoving { return nil }
        if let ref = stillAltitude, abs(alt - ref) <= Self.heldPointMaxAltitudeChange {
            // ruhig
        } else {
            stillSince = time
            stillAltitude = alt
        }
        guard let last = lastPoint, let since = stillSince,
              time.timeIntervalSince(last.timestamp) >= Self.heldPointInterval,
              time.timeIntervalSince(since) >= Self.heldPointInterval else { return nil }
        let point = TrackPoint(timestamp: time, coordinate: last.coordinate, altitude: alt, speed: 0,
                               horizontalAccuracy: last.horizontalAccuracy,
                               motion: resolveMotion(until: TimedSpeed(time: time, speed: 0)),
                               altitudeSource: vertical?.mode)
        lastRawSpeed = TimedSpeed(time: time, speed: 0)
        lastPoint = point
        lastDopplerSpeed = nil   // nächste Strecke aus der Position, nicht aus Tempo × Zeit
        metrics.currentSpeed = 0
        pending.append(point)
        metrics.pointCount += 1
        return point
    }

    /// Bewegungswerte für den neuen Punkt: Kurvenlage je Spitze mit dem Tempo genau zu deren
    /// Zeitpunkt (linear zwischen vorigem und diesem Punkt), die stärkste zählt.
    private mutating func resolveMotion(until current: TimedSpeed) -> PointMotion? {
        defer { pendingMotion = nil; pendingYaw = nil }
        guard var motion = pendingMotion else { return nil }
        let previous = lastRawSpeed ?? current
        let ratio = bodyTurnRatio
        var best: (lean: Double, radius: Double?)?
        var meanSum = 0.0, meanCount = 0
        for peak in pendingYaw ?? [] {
            let v = Self.interpolate(previous, current, at: peak.time)
            if let l = PointMotion.lean(speed: v, yawRate: peak.yawRate * ratio, tuning: tuning.motion),
               abs(l.lean) > abs(best?.lean ?? 0) { best = l }
            if let m = peak.meanYawRate { meanSum += m; meanCount += 1 }
        }
        motion.lean = best?.lean
        motion.radius = best?.radius
        motion.meanYawRate = meanCount > 0 ? meanSum / Double(meanCount) : nil
        return motion
    }

    static func interpolate(_ a: TimedSpeed, _ b: TimedSpeed, at t: Date) -> Double {
        let span = b.time.timeIntervalSince(a.time)
        guard span > 0 else { return b.speed }
        let f = min(max(t.timeIntervalSince(a.time) / span, 0), 1)
        return a.speed + (b.speed - a.speed) * f
    }

    /// Tempo aus den Positionen über bis zu `positionSpeedWindow` Sekunden, bei selteneren Fixes seit dem letzten Punkt.
    private func positionSpeed(_ r: LocationReading, since oldest: TimedPosition?) -> Double? {
        guard let from = oldest ?? lastPoint.map({ TimedPosition(time: $0.timestamp, coordinate: $0.coordinate) })
        else { return nil }
        let dt = r.timestamp.timeIntervalSince(from.time)
        return dt > 0 ? GeoMath.distance(from.coordinate, r.coordinate) / dt : nil
    }

    private func dopplerSpeed(_ r: LocationReading) -> Double? {
        guard let v = r.speed, v >= 0, let acc = r.speedAccuracy, acc <= tuning.maxSpeedAccuracy else { return nil }
        return v
    }

    private mutating func checkedDopplerSpeed(_ r: LocationReading) -> Double? {
        guard let v = dopplerSpeed(r) else { return nil }
        var check = dopplerCheck ?? DopplerCheck()
        if filter.movedAfterJump == true { check.reset() }
        let fits = check.accepts(.init(time: r.timestamp, coordinate: r.coordinate, accuracy: r.horizontalAccuracy, speed: v), tuning: tuning)
        dopplerCheck = check
        guard fits else { return nil }
        var gate = speedGate ?? SpeedGate()
        defer { speedGate = gate }
        return gate.accepts(.init(time: r.timestamp, speed: v, accuracy: r.speedAccuracy ?? 0), tuning: tuning) ? v : nil
    }

    /// Ohne neue GPS-Punkte (Signal weg) sinkt das angezeigte Tempo, statt stehen zu bleiben.
    private mutating func limitStaleSpeed(at time: Date) {
        guard metrics.currentSpeed > 0, let last = filter.lastAccepted else { return }
        let age = time.timeIntervalSince(last.timestamp)
        guard age > tuning.speedHoldTime else { return }
        let limit = (tuning.speedHoldDistance + 1.5 * (gpsDistanceFilter ?? 0)) / age
        metrics.currentSpeed = min(metrics.currentSpeed, limit < tuning.stationarySpeed ? 0 : limit)
    }

    /// Wie viele unmögliche Tempo-Sprünge nicht gezählt wurden.
    var rejectedSpeedCount: Int { (speedGate?.rejectedCount ?? 0) + (dopplerCheck?.rejectedCount ?? 0) }

    /// Aktueller Stand der Höhenschätzung (für Diagnose und Tests).
    var verticalEstimator: VerticalEstimator { vertical ?? VerticalEstimator() }

    private mutating func updateVertical(_ change: (inout VerticalEstimator) -> Void) {
        var v = vertical ?? VerticalEstimator()
        change(&v)
        vertical = v
        updateAltitude()
    }

    private mutating func updateAltitude() {
        guard let v = vertical, let alt = v.altitude else { return }
        metrics.altitudeSource = v.mode
        metrics.barometerSlope = v.lastCheck?.slope
        // Höhenmeter aus dem Verlauf des aktiven Modus (Barometer ohne Versatz bzw. GPS-Filter): Versatz-
        // korrekturen, Apples Neukalibrierung und der weiche Übergang beim Wechsel zählen so nicht mit.
        if v.modeChanges != (elevationModeChanges ?? 0) {
            elevation.rebase()
            elevationModeChanges = v.modeChanges
        }
        // Im GPS-Modus im Stand nicht zählen: Die GPS-Höhe wandert, in langen Pausen kämen Hunderte Meter zusammen.
        // Echte Änderungen gehen nicht verloren, sie zählen beim nächsten Fix in Bewegung.
        if v.mode != .gps || v.isMoving, let trend = v.trendHeight(at: v.lastTime ?? 0) {
            let hysteresis = v.mode == .gps ? max(tuning.vertical.gpsHysteresis(accuracy: lastVerticalAccuracy), tuning.altitudeHysteresis) : tuning.altitudeHysteresis
            elevation.add(trend, hysteresis: hysteresis)
        }
        metrics.ascent = elevation.ascent
        metrics.descent = elevation.descent
        metrics.currentAltitude = alt
        // Bis die Höhe steht, kann ein einzelner schlechter Startwert weit danebenliegen: Er bleibt nur vorläufig stehen.
        if v.isSettled, extremesSettled != true {
            extremesSettled = true
            metrics.maxAltitude = alt
            metrics.minAltitude = alt
        } else if v.isSettled || extremesSettled != true {
            metrics.maxAltitude = max(metrics.maxAltitude ?? alt, alt)
            metrics.minAltitude = min(metrics.minAltitude ?? alt, alt)
        }
    }
}
