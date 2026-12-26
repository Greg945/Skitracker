import Foundation

/// Akku-Profil (PLAN 5.4, FUSION_PLAN 3.3): Vorlage für den `SensorPlan`.
/// Rohwert `precise` bleibt (gespeicherte Einstellungen), heißt in der App aber „Maximal“.
nonisolated enum PowerProfile: String, Codable, Sendable, CaseIterable, Identifiable {
    case batterySaver, balanced, technique, precise, custom
    var id: String { rawValue }
    /// Die Vorlagen in der Reihenfolge der Einstellungen (ohne „Benutzerdefiniert“).
    static let templates: [PowerProfile] = [.batterySaver, .balanced, .technique, .precise]
}

/// Einstellungen, die die `PowerPolicy` braucht. Werte aus den Einstellungen der App.
nonisolated struct PowerSettings: Codable, Hashable, Sendable {
    var profile: PowerProfile = .balanced
    /// GPS im Lift drosseln (Strecke kommt dort aus der Liftlinie, Höhe vom Barometer).
    /// Gilt für die Vorlagen; bei „Benutzerdefiniert“ steht es im `customPlan`.
    var throttleInLift = true
    /// Bei längerem Stillstand GPS auf Minimum (Auto-Pause). Wie `throttleInLift`.
    var autoPause = true
    /// Altes „Benutzerdefiniert“ (vor dem `SensorPlan`): GPS während der Fahrt.
    var customAccuracy: LocationConfiguration.Accuracy = .best
    var customDistanceFilter: Double = 5
    /// Technik-Analyse: Bewegungssensoren (Gyroskop, Beschleunigung) während der Abfahrten für
    /// Aufkantwinkel, Kurven und Sprünge. Schaltet sie im Profil „Ausgewogen“ ab.
    var motionAnalysis = true
    /// Plan für „Benutzerdefiniert“ (nil = aus den alten Feldern und „Ausgewogen“ abgeleitet).
    var customPlan: SensorPlan?
    /// „Maximal für heute“: An diesem Tag gilt „Maximal“, danach wieder `profile`.
    var maximumForDay: Date?
    /// Automatisch sparen bei wenig Akku oder Stromsparmodus (FUSION_PLAN 3.5).
    var autoSave = AutoSave()

    /// Automatisch auf ein sparsameres Profil wechseln. Standard aus.
    struct AutoSave: Codable, Hashable, Sendable {
        /// Unter diesem Akkustand (%) sparen; nil = nie.
        var belowBatteryPercent: Int?
        /// Im Stromsparmodus von iOS sparen.
        var inLowPowerMode = false
        var fallbackProfile: PowerProfile = .batterySaver

        var isEnabled: Bool { belowBatteryPercent != nil || inLowPowerMode }

        enum Reason: Hashable, Sendable {
            case lowBattery(percent: Int)
            case lowPowerMode
        }

        /// Ob jetzt gespart werden soll. `battery`: Akkustand 0…1 (nil = unbekannt, z. B. beim Laden).
        func reason(battery: Double?, lowPowerMode: Bool) -> Reason? {
            if let limit = belowBatteryPercent, let b = battery, b * 100 < Double(limit) { return .lowBattery(percent: limit) }
            if inLowPowerMode, lowPowerMode { return .lowPowerMode }
            return nil
        }

        init(belowBatteryPercent: Int? = nil, inLowPowerMode: Bool = false, fallbackProfile: PowerProfile = .batterySaver) {
            self.belowBatteryPercent = belowBatteryPercent
            self.inLowPowerMode = inLowPowerMode
            self.fallbackProfile = fallbackProfile
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            belowBatteryPercent = (try? c.decodeIfPresent(Int.self, forKey: .belowBatteryPercent)) ?? nil
            inLowPowerMode = ((try? c.decodeIfPresent(Bool.self, forKey: .inLowPowerMode)) ?? nil) ?? false
            fallbackProfile = ((try? c.decodeIfPresent(PowerProfile.self, forKey: .fallbackProfile)) ?? nil) ?? .batterySaver
        }
    }

    static let standard = PowerSettings()

    /// Profil, das gerade gilt („Maximal für heute“ hat Vorrang).
    func activeProfile(at date: Date = .now, calendar: Calendar = .current) -> PowerProfile {
        if let day = maximumForDay, calendar.isDate(day, inSameDayAs: date) { return .precise }
        return profile
    }

    /// Ob „Maximal für heute“ gerade gilt.
    func isMaximumForToday(at date: Date = .now, calendar: Calendar = .current) -> Bool {
        maximumForDay.map { calendar.isDate($0, inSameDayAs: date) } ?? false
    }

    /// Der gültige Plan (Vorlage des aktiven Profils oder der eigene Plan).
    func plan(at date: Date = .now) -> SensorPlan { plan(for: activeProfile(at: date)) }

    /// Plan eines Profils mit den Einstellungen des Nutzers (Lift-Drosselung, Auto-Pause, Technik).
    func plan(for profile: PowerProfile) -> SensorPlan {
        if profile == .custom { return customPlan ?? legacyCustomPlan }
        var p = SensorPlan.template(profile)
        p.throttleInLift = p.throttleInLift && throttleInLift
        p.autoPause = p.autoPause && autoPause
        if profile == .balanced, !motionAnalysis { p.motion = .off }
        return p
    }

    /// Altes „Benutzerdefiniert“: Ausgewogen mit eigener GPS-Einstellung während der Fahrt.
    private var legacyCustomPlan: SensorPlan {
        var p = plan(for: .balanced)
        p.runGPS = LocationConfiguration(accuracy: customAccuracy, distanceFilter: customDistanceFilter)
        return p
    }

    /// Einstellungen beim automatischen Sparen: Ersatzprofil, „Maximal für heute“ ruht.
    func saving() -> PowerSettings {
        var s = self
        s.profile = autoSave.fallbackProfile
        s.maximumForDay = nil
        return s
    }

    /// Schlüssel für die Akku-Messung des gerade gültigen Plans.
    func batteryKey(at date: Date = .now) -> String {
        let p = activeProfile(at: date)
        return BatteryStats.key(profile: p, plan: plan(for: p))
    }

    /// Ob die Bewegungssensoren laufen sollen.
    var usesMotionSensors: Bool { plan().motion != .off }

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
        customPlan = (try? c.decodeIfPresent(SensorPlan.self, forKey: .customPlan)) ?? nil
        maximumForDay = (try? c.decodeIfPresent(Date.self, forKey: .maximumForDay)) ?? nil
        autoSave = value(.autoSave, d.autoSave)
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
        /// Bewegungssensoren schon starten, wenn es im Lift über so viele Sekunden nicht mehr steigt
        /// (Rate unter `liftExitClimbRate`), also bevor der Zustand nach `liftExitWindow` auf Fahrt wechselt.
        /// Sonst beginnen die IMU-Daten erst mitten in der Abfahrt (FUSION_PLAN 10, Nacharbeit).
        var liftEndingWindow: TimeInterval = 3
        /// Schneller als das (m/s) oder diese Höhenänderung (m) weckt aus dem Stillstand.
        var wakeSpeed = 1.5
        var wakeAltitudeChange = 4.0
        /// So weit (m, und weiter als die gemeldete Genauigkeit) vom Ort der Pause weckt auch ohne Tempo: Grobe Ortungen haben oft
        /// keins, und ohne Barometer fehlt die Höhenänderung. Umsonst wecken kostet 2 min GPS, Verschlafen die Abfahrt.
        // DEVICE-VERIFY: Weckt es in Hütten zu oft? Protokoll, Zeilen mit „Zustand“.
        var wakeDistance = 50.0
        /// Mindestabstand (s) zwischen Wechseln moving ↔ lift, damit es nicht flattert.
        var minSwitchInterval: TimeInterval = 20
        /// Höhe kommt aus dem GPS (Barometer fehlt oder reagiert nicht, KORREKTUR2 1.3): längere Fenster,
        /// sonst täuscht das GPS-Rauschen einen Lift vor oder beendet ihn.
        // DEVICE-VERIFY: Sensorstart nach dem Lift kommt so etwa 10–14 s nach Beginn der Abfahrt (mit Barometer ≤ 4 s).
        var gpsLiftWindow: TimeInterval = 60
        var gpsLiftEndingWindow: TimeInterval = 15
        var gpsLiftExitWindow: TimeInterval = 20
        var gpsWakeAltitudeChange = 10.0
        /// Höhenschätzung (Barometer-Prüfung), wie in der Engine.
        var vertical = VerticalTuning()
        var maxAbsoluteAltitudeAccuracy = 20.0

        /// false: GPS läuft im Lift wie auf der Fahrt, egal was der Plan sagt (Testmodus Gehen).
        var allowsLiftThrottle = true

        var keepAltitudes: TimeInterval { max(liftWindow, gpsLiftWindow) }
    }

    var settings: PowerSettings {
        didSet { plan = settings.plan() }
    }
    var tuning = Tuning()
    /// Gültiger Plan (beim Setzen der Einstellungen aufgelöst, nicht bei jedem Ereignis).
    private(set) var plan: SensorPlan

    private(set) var state: State = .moving
    private var lastSwitch: Date?
    private var stillSince: Date?
    private var stillAltitude: Double?
    /// Ort, an dem die Pause begann.
    private var stillAt: GeoPoint?
    /// (Zeit, Höhe) der letzten Sekunden, im Verlauf des aktiven Höhen-Modus (`VerticalEstimator.trendHeight`)
    private var altitudes: [(Date, Double)] = []
    private(set) var vertical = VerticalEstimator()
    private var seenModeChanges = 0
    private var lastSpeed: Double?

    init(settings: PowerSettings = .standard, tuning: Tuning = Tuning()) {
        self.settings = settings
        self.tuning = tuning
        plan = settings.plan()
    }

    /// GPS-Einstellung für den aktuellen Zustand.
    var configuration: LocationConfiguration {
        plan.configuration(for: state == .lift && !tuning.allowsLiftThrottle ? .moving : state)
    }

    /// Im Lift, aber das Steigen hat aufgehört (Bergstation): gleich beginnt vermutlich die Abfahrt.
    var liftEnding: Bool {
        guard state == .lift, let recent = climbRate(over: gpsMode ? tuning.gpsLiftEndingWindow : tuning.liftEndingWindow)
        else { return false }
        return recent < tuning.liftExitClimbRate
    }

    /// Ob die Bewegungssensoren jetzt laufen sollen (Plan, Zustand, Ende der Liftfahrt).
    var motionActive: Bool { plan.motionActive(in: state, liftEnding: liftEnding) }

    /// Höhe kommt gerade aus dem GPS (längere Fenster).
    var gpsMode: Bool { vertical.mode == .gps }

    static func configuration(for state: State, settings: PowerSettings) -> LocationConfiguration {
        settings.plan().configuration(for: state)
    }

    /// Verarbeitet ein Ereignis. Gibt die neue GPS-Einstellung zurück, wenn sie sich ändert.
    mutating func process(_ event: SensorEvent) -> LocationConfiguration? {
        let before = configuration
        let time = event.timestamp
        switch event {
        case .location(let r):
            vertical.addGPS(altitude: r.altitude, verticalAccuracy: r.verticalAccuracy, speed: r.speed.flatMap { $0 >= 0 ? $0 : nil }, at: time, tuning: tuning.vertical)
            if gpsMode { recordAltitude(at: time) }
            if let v = r.speed { lastSpeed = v }
            let v = r.speed ?? lastSpeed ?? 0
            if state == .stationary, v >= tuning.wakeSpeed || movedAway(r) { wake(at: time) }
            if v < tuning.stationarySpeed {
                if stillSince == nil { stillSince = time; stillAltitude = altitudes.last?.1; stillAt = r.coordinate }
            } else if v >= tuning.wakeSpeed || state != .stationary {
                stillSince = nil
            }
        case .altitude(let r):
            vertical.addBarometer(r.relativeAltitude, at: time, tuning: tuning.vertical)
            recordAltitude(at: time)
        case .absoluteAltitude(let r):
            if tuning.vertical.usesBarometer {
                vertical.addAbsolute(altitude: r.altitude, accuracy: r.accuracy, at: time,
                                     maxAccuracy: tuning.maxAbsoluteAltitudeAccuracy)
            }
        case .activity(let r):
            // Der Bewegungs-Coprozessor merkt Gehen sofort, auch ohne GPS-Punkte.
            if state == .stationary, r.confidence != .low,
               [.walking, .running, .automotive, .cycling].contains(r.kind) {
                wake(at: time)
            }
        case .motion, .imu:
            break
        }
        update(at: time)
        let after = configuration
        return after != before ? after : nil
    }

    /// Höhe für Steigrate und Aufwachen merken. Nach einem Wechsel Barometer ↔ GPS beginnt der Verlauf neu.
    private mutating func recordAltitude(at time: Date) {
        if vertical.modeChanges != seenModeChanges {
            seenModeChanges = vertical.modeChanges
            altitudes.removeAll()
            if stillSince != nil { stillAltitude = nil }
        }
        guard let h = vertical.trendHeight(at: time.timeIntervalSinceReferenceDate) else { return }
        altitudes.append((time, h))
        altitudes.removeAll { time.timeIntervalSince($0.0) > tuning.keepAltitudes }
        let wakeChange = gpsMode ? tuning.gpsWakeAltitudeChange : tuning.wakeAltitudeChange
        if state == .stationary, let base = stillAltitude, abs(h - base) >= wakeChange {
            wake(at: time)
        }
        if stillSince != nil, stillAltitude == nil { stillAltitude = h }
    }

    private func movedAway(_ r: LocationReading) -> Bool {
        guard let stillAt, r.horizontalAccuracy >= 0 else { return false }
        return GeoMath.distance(stillAt, r.coordinate) > max(tuning.wakeDistance, r.horizontalAccuracy)
    }

    private mutating func wake(at time: Date) {
        stillAt = nil
        stillSince = nil
        stillAltitude = nil
        set(.moving, at: time)
    }

    private mutating func update(at time: Date) {
        if plan.autoPause, let since = stillSince, time.timeIntervalSince(since) >= tuning.stationaryAfter,
           state != .stationary {
            set(.stationary, at: time)
            return
        }
        guard state != .stationary else { return }
        if state == .lift, let recent = climbRate(over: gpsMode ? tuning.gpsLiftExitWindow : tuning.liftExitWindow),
           recent < tuning.liftExitClimbRate {
            set(.moving, at: time)
            return
        }
        let climbing = climbRate(over: gpsMode ? tuning.gpsLiftWindow : tuning.liftWindow).map { $0 >= tuning.liftClimbRate } ?? false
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
