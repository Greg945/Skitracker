import Foundation

/// Was in welchem Zustand (Fahrt, Lift, Stillstand) misst und was mit den Daten passiert
/// (FUSION_PLAN 3.2). Die Akku-Profile sind Vorlagen für diesen Plan; „Benutzerdefiniert“ stellt
/// jedes Feld einzeln ein.
nonisolated struct SensorPlan: Codable, Hashable, Sendable {
    /// Wie stark die Bewegungssensoren (Beschleunigung, Gyroskop) laufen.
    enum MotionLevel: String, Codable, CaseIterable, Sendable, Identifiable {
        /// keine Bewegungssensoren
        case off
        /// 25 Hz, nur Kennzahlen je Sekunde (Aufkantwinkel, G-Kraft, Sprünge)
        case basic
        /// 50 Hz, Rohdaten gespeichert, Fusion und Schwunganalyse möglich
        case technique
        /// 100 Hz (höchste Rate von CoreMotion), Rohdaten, Fusion
        case maximum

        var id: String { rawValue }

        /// Messungen pro Sekunde (0 = aus).
        var sampleRate: Double {
            switch self {
            case .off: 0
            case .basic: 25
            case .technique: 50
            case .maximum: 100
            }
        }

        /// Ob die Rohdaten (jede einzelne Messung) gespeichert werden; nötig für die Fusion.
        var storesRaw: Bool { self == .technique || self == .maximum }
    }

    /// Wann die Fusion (GPS + Bewegungssensoren, geglättet) je Abfahrt rechnet.
    enum FusionTiming: String, Codable, CaseIterable, Sendable, Identifiable {
        case off
        /// im Lift, sobald eine Abfahrt zu Ende ist
        case afterRun
        /// beim Beenden des Skitags
        case dayEnd
        /// nur, während das iPhone lädt und die App offen ist
        case whileCharging
        /// nur über „Neu berechnen“ in der Abfahrt
        case manual

        var id: String { rawValue }
    }

    /// GPS während der Fahrt (und beim Gehen).
    var runGPS: LocationConfiguration
    /// GPS im Lift, wenn `throttleInLift`.
    var liftGPS: LocationConfiguration
    /// GPS in der Auto-Pause.
    var pauseGPS: LocationConfiguration
    var throttleInLift: Bool
    var autoPause: Bool
    var motion: MotionLevel
    /// Bewegungssensoren auch im Lift und in Pausen (Sturz-Hinweis, Liftanalyse); sonst angehalten.
    var motionInLift: Bool
    var fusion: FusionTiming
    /// So viele Tage bleiben die IMU-Rohdaten liegen; nil = bis man sie selbst löscht.
    var keepRawDays: Int?

    /// Die Fusion läuft nur mit gespeicherten Rohdaten.
    var fusionEnabled: Bool { motion.storesRaw && fusion != .off }

    /// GPS-Einstellung für einen Zustand der `PowerPolicy`.
    func configuration(for state: PowerPolicy.State) -> LocationConfiguration {
        switch state {
        case .moving: runGPS
        case .lift: throttleInLift ? liftGPS : runGPS
        case .stationary: pauseGPS
        }
    }

    /// Ob die Bewegungssensoren in diesem Zustand laufen. `liftEnding`: im Lift, aber es steigt nicht
    /// mehr (Bergstation) – dann laufen sie schon, damit die Abfahrt von Anfang an Rohdaten hat.
    func motionActive(in state: PowerPolicy.State, liftEnding: Bool = false) -> Bool {
        guard motion != .off else { return false }
        return state == .moving || motionInLift || (state == .lift && liftEnding)
    }

    /// Geschätzte Rohdatenmenge pro Stunde Fahrt (MB), für die Hinweistexte.
    /// 44 Byte je Messung (`ImuFileCodec`).
    var rawMegabytesPerHour: Double {
        motion.storesRaw ? motion.sampleRate * 3600 * Double(ImuFileCodec.bytesPerSample) / 1_000_000 : 0
    }

    /// Stabiler Fingerabdruck (Akku-Messung je Plan bei „Benutzerdefiniert“).
    var fingerprint: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(self)) ?? Data()
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325          // FNV-1a, 64 bit
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    // MARK: Vorlagen (FUSION_PLAN 3.3)

    static func template(_ profile: PowerProfile) -> SensorPlan {
        switch profile {
        case .batterySaver:
            SensorPlan(runGPS: .batterySaver,
                       liftGPS: LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 80),
                       pauseGPS: LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 200),
                       throttleInLift: true, autoPause: true, motion: .off, motionInLift: false,
                       fusion: .off, keepRawDays: 14)
        case .balanced, .custom:
            SensorPlan(runGPS: .balanced, liftGPS: .idle,
                       pauseGPS: LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 100),
                       throttleInLift: true, autoPause: true, motion: .basic, motionInLift: false,
                       fusion: .off, keepRawDays: 14)
        case .technique:
            SensorPlan(runGPS: LocationConfiguration(accuracy: .best, distanceFilter: 0), liftGPS: .idle,
                       pauseGPS: LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 100),
                       throttleInLift: true, autoPause: true, motion: .technique, motionInLift: false,
                       fusion: .afterRun, keepRawDays: 14)
        case .precise:
            SensorPlan(runGPS: .precise, liftGPS: .precise, pauseGPS: .idle,
                       throttleInLift: false, autoPause: true, motion: .maximum, motionInLift: true,
                       fusion: .afterRun, keepRawDays: nil)
        }
    }

    init(runGPS: LocationConfiguration, liftGPS: LocationConfiguration, pauseGPS: LocationConfiguration,
         throttleInLift: Bool, autoPause: Bool, motion: MotionLevel, motionInLift: Bool,
         fusion: FusionTiming, keepRawDays: Int?) {
        self.runGPS = runGPS
        self.liftGPS = liftGPS
        self.pauseGPS = pauseGPS
        self.throttleInLift = throttleInLift
        self.autoPause = autoPause
        self.motion = motion
        self.motionInLift = motionInLift
        self.fusion = fusion
        self.keepRawDays = keepRawDays
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(runGPS, forKey: .runGPS)
        try c.encode(liftGPS, forKey: .liftGPS)
        try c.encode(pauseGPS, forKey: .pauseGPS)
        try c.encode(throttleInLift, forKey: .throttleInLift)
        try c.encode(autoPause, forKey: .autoPause)
        try c.encode(motion, forKey: .motion)
        try c.encode(motionInLift, forKey: .motionInLift)
        try c.encode(fusion, forKey: .fusion)
        try c.encode(keepRawDays, forKey: .keepRawDays)   // null = immer behalten
    }

    private enum CodingKeys: String, CodingKey {
        case runGPS, liftGPS, pauseGPS, throttleInLift, autoPause, motion, motionInLift, fusion, keepRawDays
    }

    /// Tolerant: fehlende oder unbekannte Felder bekommen den Wert der Vorlage „Ausgewogen“.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SensorPlan.template(.balanced)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        runGPS = value(.runGPS, d.runGPS)
        liftGPS = value(.liftGPS, d.liftGPS)
        pauseGPS = value(.pauseGPS, d.pauseGPS)
        throttleInLift = value(.throttleInLift, d.throttleInLift)
        autoPause = value(.autoPause, d.autoPause)
        motion = value(.motion, d.motion)
        motionInLift = value(.motionInLift, d.motionInLift)
        fusion = value(.fusion, d.fusion)
        keepRawDays = c.contains(.keepRawDays) ? ((try? c.decodeIfPresent(Int.self, forKey: .keepRawDays)) ?? nil) : d.keepRawDays
    }
}
