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
    private(set) var metrics = TrackingMetrics()

    private var filter = LocationFilter()
    private var fusion = AltitudeFusion()
    private var elevation = ElevationCounter()
    private var speed = SpeedEstimator()
    private var lastPoint: TrackPoint?
    private var lastDopplerSpeed: Double?
    /// Seit wann die Höhe ruhig ist (für Stand-Punkte). Optional, damit ältere gespeicherte
    /// Zustände ohne dieses Feld lesbar bleiben.
    private var stillSince: Date?
    private var stillAltitude: Double?
    /// Bewegungssensor-Werte seit dem letzten Punkt (Technik-Analyse), landen im nächsten Punkt.
    private var pendingMotion: PointMotion?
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

        switch event {
        case .altitude(let r):
            fusion.addBarometer(r.relativeAltitude)
            updateAltitude()
            return holdPointIfStill(at: r.timestamp)
        case .absoluteAltitude(let r):
            fusion.addAbsolute(r, tuning: tuning)
            updateAltitude()
            return nil
        case .motion(let m):
            if m.yawRate != nil {
                var motion = pendingMotion ?? PointMotion()
                motion.add(m)
                pendingMotion = motion
            }
            return nil
        case .activity, .imu:
            return nil
        case .location(let r):
            return processLocation(r)
        }
    }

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
        fusion.addGPS(altitude: r.altitude, verticalAccuracy: r.verticalAccuracy, at: r.timestamp, tuning: tuning)
        if !fusion.hasBarometer { updateAltitude() }

        // Geschwindigkeit: Doppler, wenn verlässlich; sonst aus Strecke/Zeit.
        var raw = dopplerSpeed(r)
        if raw == nil, let last = lastPoint {
            let dt = r.timestamp.timeIntervalSince(last.timestamp)
            if dt > 0 { raw = GeoMath.distance(last.coordinate, r.coordinate) / dt }
        }
        speed.add(rawSpeed: raw ?? 0, tuning: tuning)
        metrics.currentSpeed = speed.current
        metrics.maxSpeed = speed.maxSpeed

        let point = TrackPoint(timestamp: r.timestamp, coordinate: r.coordinate,
                               altitude: fusion.altitude ?? r.altitude ?? 0,
                               speed: speed.current, horizontalAccuracy: r.horizontalAccuracy,
                               motion: pendingMotion)
        pendingMotion = nil

        // Strecke und Bewegungszeit nur, wenn man sich wirklich bewegt (kein GPS-Zittern im Stand).
        // Mit verlässlicher Doppler-Geschwindigkeit an beiden Enden wird die Geschwindigkeit
        // integriert: Positionsrauschen macht die Strecke sonst ~10 % zu lang (Zickzack).
        if let last = lastPoint {
            let dt = r.timestamp.timeIntervalSince(last.timestamp)
            let moving = (raw ?? 0) >= tuning.stationarySpeed
            if moving, dt > 0, dt <= tuning.maxGapForDistance {
                if let v = dopplerSpeed(r), let v0 = lastDopplerSpeed {
                    metrics.distance += (v + v0) / 2 * dt
                } else {
                    metrics.distance += GeoMath.distance(last.coordinate, r.coordinate)
                }
                metrics.movingTime += dt
            }
        }
        lastDopplerSpeed = dopplerSpeed(r)
        lastPoint = point
        pending.append(point)
        metrics.pointCount += 1
        return point
    }

    private mutating func holdPointIfStill(at time: Date) -> TrackPoint? {
        guard let alt = fusion.altitude else { return nil }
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
                               horizontalAccuracy: last.horizontalAccuracy, motion: pendingMotion)
        pendingMotion = nil
        lastPoint = point
        lastDopplerSpeed = nil   // nächste Strecke aus der Position, nicht aus Tempo × Zeit
        metrics.currentSpeed = 0
        pending.append(point)
        metrics.pointCount += 1
        return point
    }

    private func dopplerSpeed(_ r: LocationReading) -> Double? {
        guard let v = r.speed, v >= 0, let acc = r.speedAccuracy, acc <= tuning.maxSpeedAccuracy else { return nil }
        return v
    }

    private mutating func updateAltitude() {
        guard let alt = fusion.altitude else { return }
        elevation.add(alt, hysteresis: tuning.altitudeHysteresis)
        metrics.ascent = elevation.ascent
        metrics.descent = elevation.descent
        metrics.currentAltitude = alt
        metrics.maxAltitude = max(metrics.maxAltitude ?? alt, alt)
        metrics.minAltitude = min(metrics.minAltitude ?? alt, alt)
    }
}
