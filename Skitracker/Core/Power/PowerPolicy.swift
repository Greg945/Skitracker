import Foundation

/// Akku-Profil (PLAN 5.4). Bestimmt, wie genau und wie oft GPS in jedem Zustand misst.
nonisolated enum PowerProfile: String, Codable, Sendable, CaseIterable, Identifiable {
    case batterySaver, balanced, precise, custom
    var id: String { rawValue }
}

/// Einstellungen, die die `PowerPolicy` braucht. Werte aus den Einstellungen der App.
nonisolated struct PowerSettings: Codable, Hashable, Sendable {
    var profile: PowerProfile = .balanced
    /// GPS im Lift drosseln (Strecke kommt dort aus der Liftlinie, Höhe vom Barometer).
    var throttleInLift = true
    /// Bei längerem Stillstand GPS auf Minimum (Auto-Pause).
    var autoPause = true
    /// Nur für „Benutzerdefiniert“: GPS während der Fahrt.
    var customAccuracy: LocationConfiguration.Accuracy = .best
    var customDistanceFilter: Double = 5
    /// Technik-Analyse: Bewegungssensoren (Gyroskop, Beschleunigung) während der Abfahrten für
    /// Aufkantwinkel, Kurven und Sprünge. Im Lift und in Pausen angehalten. Nicht im Akku-Sparer.
    var motionAnalysis = true

    static let standard = PowerSettings()

    /// Ob die Bewegungssensoren laufen sollen.
    var usesMotionSensors: Bool {
        profile == .precise || (motionAnalysis && profile != .batterySaver)
    }

    init() {}

    /// Tolerant: Fehlende (neue) Felder bekommen den Standardwert, statt alle Einstellungen zu verlieren.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PowerSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        profile = value(.profile, d.profile)
        throttleInLift = value(.throttleInLift, d.throttleInLift)
        autoPause = value(.autoPause, d.autoPause)
        customAccuracy = value(.customAccuracy, d.customAccuracy)
        customDistanceFilter = value(.customDistanceFilter, d.customDistanceFilter)
        motionAnalysis = value(.motionAnalysis, d.motionAnalysis)
    }
}

/// Steuert GPS je nach erkanntem Zustand: Fahrt (genau), Lift (gedrosselt), Stillstand (Minimum).
///
/// Bewusst einfach und schnell, damit es live bei jedem Sensorereignis laufen kann. Die genaue
/// Einteilung des Tages macht später der `SegmentDetector`; hier zählt nur, schnell wieder
/// aufzuwachen, wenn es weitergeht. Fast stromlose Sensoren (Barometer, Bewegungs-Coprozessor)
/// wecken aus dem Stillstand, weil GPS dann kaum noch Punkte liefert.
nonisolated struct PowerPolicy: Sendable {
    enum State: String, Codable, Sendable, CaseIterable {
        /// Abfahrt, Gehen, alles in Bewegung
        case moving
        /// gleichmäßig bergauf: Lift
        case lift
        /// Stillstand: Hütte, Anstehen, Pause
        case stationary
    }

    struct Tuning: Sendable {
        /// Unter dieser Geschwindigkeit (m/s) zählt man als stehend.
        var stationarySpeed = 0.8
        /// So lange (s) stehen, bis GPS gedrosselt wird.
        var stationaryAfter: TimeInterval = 120
        /// Steigen über dieser Rate (m/s, gemittelt über `liftWindow`) = Lift.
        var liftClimbRate = 0.5
        var liftWindow: TimeInterval = 30
        /// Aus dem Lift sofort heraus, wenn es über so viele Sekunden nicht mehr steigt
        /// (Abfahrt beginnt: GPS muss gleich genau sein).
        var liftExitWindow: TimeInterval = 8
        var liftExitClimbRate = 0.15
        /// Schneller als das (m/s) oder diese Höhenänderung (m) weckt aus dem Stillstand.
        var wakeSpeed = 1.5
        var wakeAltitudeChange = 4.0
        /// Mindestabstand (s) zwischen Wechseln moving ↔ lift, damit es nicht flattert.
        var minSwitchInterval: TimeInterval = 20
    }

    var settings: PowerSettings
    var tuning = Tuning()

    private(set) var state: State = .moving
    private var lastSwitch: Date?
    private var stillSince: Date?
    private var stillAltitude: Double?
    /// (Zeit, Barometer-Höhe) der letzten `liftWindow` Sekunden
    private var altitudes: [(Date, Double)] = []
    private var lastSpeed: Double?

    init(settings: PowerSettings = .standard, tuning: Tuning = Tuning()) {
        self.settings = settings
        self.tuning = tuning
    }

    /// GPS-Einstellung für den aktuellen Zustand.
    var configuration: LocationConfiguration { Self.configuration(for: state, settings: settings) }

    static func configuration(for state: State, settings: PowerSettings) -> LocationConfiguration {
        let profile = settings.profile
        switch state {
        case .moving:
            switch profile {
            case .batterySaver: return .batterySaver
            case .balanced: return .balanced
            case .precise: return .precise
            case .custom: return LocationConfiguration(accuracy: settings.customAccuracy,
                                                       distanceFilter: settings.customDistanceFilter)
            }
        case .lift:
            guard settings.throttleInLift else { return configuration(for: .moving, settings: settings) }
            switch profile {
            case .batterySaver: return LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 80)
            case .precise: return LocationConfiguration(accuracy: .tenMeters, distanceFilter: 10)
            case .balanced, .custom: return .idle
            }
        case .stationary:
            switch profile {
            case .batterySaver: return LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 200)
            case .precise: return .idle
            case .balanced, .custom: return LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 100)
            }
        }
    }

    /// Verarbeitet ein Ereignis. Gibt die neue GPS-Einstellung zurück, wenn sie sich ändert.
    mutating func process(_ event: SensorEvent) -> LocationConfiguration? {
        let before = configuration
        let time = event.timestamp
        switch event {
        case .location(let r):
            if let v = r.speed { lastSpeed = v }
            let v = r.speed ?? lastSpeed ?? 0
            if v >= tuning.wakeSpeed, state == .stationary { wake(at: time) }
            if v < tuning.stationarySpeed {
                if stillSince == nil { stillSince = time; stillAltitude = altitudes.last?.1 }
            } else if v >= tuning.wakeSpeed || state != .stationary {
                stillSince = nil
            }
        case .altitude(let r):
            altitudes.append((time, r.relativeAltitude))
            altitudes.removeAll { time.timeIntervalSince($0.0) > tuning.liftWindow }
            if state == .stationary, let base = stillAltitude,
               abs(r.relativeAltitude - base) >= tuning.wakeAltitudeChange {
                wake(at: time)
            }
            if stillSince != nil, stillAltitude == nil { stillAltitude = r.relativeAltitude }
        case .activity(let r):
            // Der Bewegungs-Coprozessor merkt Gehen sofort, auch ohne GPS-Punkte.
            if state == .stationary, r.confidence != .low,
               [.walking, .running, .automotive, .cycling].contains(r.kind) {
                wake(at: time)
            }
        case .absoluteAltitude, .motion:
            break
        }
        update(at: time)
        let after = configuration
        return after != before ? after : nil
    }

    private mutating func wake(at time: Date) {
        stillSince = nil
        stillAltitude = nil
        set(.moving, at: time)
    }

    private mutating func update(at time: Date) {
        if settings.autoPause, let since = stillSince, time.timeIntervalSince(since) >= tuning.stationaryAfter,
           state != .stationary {
            set(.stationary, at: time)
            return
        }
        guard state != .stationary else { return }
        if state == .lift, let recent = climbRate(over: tuning.liftExitWindow), recent < tuning.liftExitClimbRate {
            set(.moving, at: time)
            return
        }
        let climbing = climbRate(over: tuning.liftWindow).map { $0 >= tuning.liftClimbRate } ?? false
        let target: State = climbing ? .lift : .moving
        if target != state, time.timeIntervalSince(lastSwitch ?? .distantPast) >= tuning.minSwitchInterval {
            set(target, at: time)
        }
    }

    /// Mittlere Steigrate über die letzten `window` Sekunden (m/s), wenn das Fenster gut gefüllt ist.
    private func climbRate(over window: TimeInterval) -> Double? {
        guard let last = altitudes.last,
              let first = altitudes.first(where: { last.0.timeIntervalSince($0.0) <= window }) else { return nil }
        let dt = last.0.timeIntervalSince(first.0)
        guard dt >= window * 0.6 else { return nil }
        return (last.1 - first.1) / dt
    }

    private mutating func set(_ s: State, at time: Date) {
        guard s != state else { return }
        state = s
        lastSwitch = time
    }
}
