import Foundation

/// Letzte Rohwerte aller Sensoren mit Zählern und Raten, für die Entwickler-Ansicht.
/// Reiner Wert-Typ: wird je Ereignis fortgeschrieben (billig) und gedrosselt veröffentlicht.
nonisolated struct SensorSnapshot: Hashable, Sendable {
    var location: LocationReading?
    var altitude: AltitudeReading?
    var activity: ActivityReading?
    var absoluteAltitude: AbsoluteAltitudeReading?
    var motion: MotionReading?

    var locationCount = 0
    var altitudeCount = 0
    var activityCount = 0
    var absoluteAltitudeCount = 0
    var motionCount = 0
    /// IMU-Rohmessungen (nur wenn der Plan sie speichert).
    var imuSampleCount = 0
    /// Stärkster Stoß seit Beginn, g.
    var maxPeakAcceleration = 0.0

    /// Zeit (Sensoruhr) des ersten und letzten Ereignisses.
    var firstEvent: Date?
    var lastEvent: Date?

    /// Gleitender Abstand zwischen zwei Messungen derselben Art, s.
    var locationInterval: TimeInterval?
    var altitudeInterval: TimeInterval?

    /// Steigrate laut Barometer, m/s (positiv = bergauf), gleitend geglättet.
    var verticalSpeed: Double?

    /// Seit wann die aktuelle Bewegungsart gilt.
    var activitySince: Date?
    /// Höhenschätzung mit Barometer-Prüfung (Modus, Steigung k), wie in der Engine (KORREKTUR2 1.4).
    var vertical = VerticalEstimator()
    var verticalTuning = VerticalTuning.standard

    /// Gewicht des neuesten Werts in den gleitenden Mitteln.
    static let smoothing = 0.25

    var eventCount: Int { locationCount + altitudeCount + activityCount + absoluteAltitudeCount + motionCount }

    /// Alter des letzten GPS-Punkts relativ zum neuesten Ereignis (Sensoruhr, passt auch zu Replays).
    var locationAge: TimeInterval? {
        guard let t = location?.timestamp, let last = lastEvent else { return nil }
        return max(0, last.timeIntervalSince(t))
    }

    var altitudeAge: TimeInterval? {
        guard let t = altitude?.timestamp, let last = lastEvent else { return nil }
        return max(0, last.timeIntervalSince(t))
    }

    /// Messungen pro Sekunde aus dem gleitenden Abstand.
    static func rate(_ interval: TimeInterval?) -> Double? {
        guard let interval, interval > 0 else { return nil }
        return 1 / interval
    }

    mutating func record(_ event: SensorEvent) {
        let time = event.timestamp
        if firstEvent == nil { firstEvent = time }
        if lastEvent.map({ time > $0 }) ?? true { lastEvent = time }

        switch event {
        case .location(let r):
            locationCount += 1
            if let prev = location {
                let dt = r.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 { locationInterval = Self.blend(locationInterval, dt) }
            }
            location = r
            vertical.addGPS(altitude: r.altitude, verticalAccuracy: r.verticalAccuracy, speed: r.speed.flatMap { $0 >= 0 ? $0 : nil }, at: r.timestamp, tuning: verticalTuning)
        case .altitude(let r):
            vertical.addBarometer(r.relativeAltitude, at: r.timestamp, tuning: verticalTuning)
            altitudeCount += 1
            if let prev = altitude {
                let dt = r.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 {
                    altitudeInterval = Self.blend(altitudeInterval, dt)
                    verticalSpeed = Self.blend(verticalSpeed, (r.relativeAltitude - prev.relativeAltitude) / dt)
                }
            }
            altitude = r
        case .activity(let r):
            activityCount += 1
            if activity?.kind != r.kind { activitySince = r.since ?? r.timestamp }
            activity = r
        case .absoluteAltitude(let r):
            absoluteAltitudeCount += 1
            absoluteAltitude = r
        case .motion(let r):
            motionCount += 1
            maxPeakAcceleration = max(maxPeakAcceleration, r.peakAcceleration)
            motion = r
        case .imu(let b):
            imuSampleCount += b.samples.count
        }
    }

    private static func blend(_ old: Double?, _ new: Double) -> Double? {
        guard new.isFinite else { return old }
        guard let old else { return new }
        return old + smoothing * (new - old)
    }
}
