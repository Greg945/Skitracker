import Foundation

/// Einstellungen für Auto-Start und Auto-Stopp (PLAN 3.1, Standard aus).
nonisolated struct AutomationSettings: Codable, Hashable, Sendable {
    enum StartMode: String, Codable, Sendable, CaseIterable, Identifiable {
        /// Mitteilung „Skitag starten?“, Start per Tipp
        case ask
        /// Direkt starten (braucht „Immer“; DEVICE-VERIFY: Start aus dem Hintergrund)
        case automatic
        var id: String { rawValue }
    }

    var autoStart = false
    var startMode: StartMode = .ask
    var autoStop = false
    /// Nach einem wahrscheinlichen Sturz „Alles in Ordnung?“ fragen.
    var fallHint = true

    static let standard = AutomationSettings()

    init() {}

    /// Fehlende Felder (ältere gespeicherte Einstellungen) bekommen den Standardwert.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        autoStart = try c.decodeIfPresent(Bool.self, forKey: .autoStart) ?? false
        startMode = try c.decodeIfPresent(StartMode.self, forKey: .startMode) ?? .ask
        autoStop = try c.decodeIfPresent(Bool.self, forKey: .autoStop) ?? false
        fallHint = try c.decodeIfPresent(Bool.self, forKey: .fallHint) ?? true
    }
}

/// Die Fläche um ein Skigebiet, die für den Auto-Start überwacht wird.
nonisolated struct ResortRegion: Hashable, Sendable {
    var id: String
    var center: GeoPoint
    /// m
    var radius: Double

    /// Kreis um die bbox des Skigebiets, gedeckelt (DEVICE-VERIFY: wie früh iOS das Betreten meldet).
    static func around(_ manifest: ResortManifest, maxRadius: Double = 10_000) -> ResortRegion? {
        guard manifest.bbox.count == 4 else { return nil }
        let b = manifest.bbox
        let center = GeoPoint(latitude: (b[1] + b[3]) / 2, longitude: (b[0] + b[2]) / 2)
        let corner = GeoPoint(latitude: b[3], longitude: b[2])
        return ResortRegion(id: manifest.id, center: center, radius: min(GeoMath.distance(center, corner), maxRadius))
    }

    func contains(_ p: GeoPoint) -> Bool { GeoMath.distance(center, p) <= radius }
}

/// Wann ein laufender Skitag automatisch endet: nach dem Verlassen des Skigebiets oder am späten
/// Nachmittag nach langer Ruhe (Hotel, Après-Ski). Rein, damit testbar.
nonisolated struct AutoStopRule: Sendable {
    /// Ab dieser Uhrzeit (Stunde, Ortszeit) darf lange Ruhe den Tag beenden.
    var earliestHour = 15
    /// So lange Stillstand (s) beendet den Tag am Nachmittag.
    var idleDuration: TimeInterval = 45 * 60
    /// So lange (s) außerhalb des Skigebiets beendet den Tag.
    var outsideDuration: TimeInterval = 20 * 60
    var calendar = Calendar.current

    enum Reason: String, Sendable { case leftResort, idleInAfternoon }

    /// - Parameters:
    ///   - lastMovement: letzte Bewegung (Geschwindigkeit über Stillstand)
    ///   - leftResortAt: seit wann man außerhalb des Skigebiets ist (nil = drin)
    func shouldStop(now: Date, lastMovement: Date?, leftResortAt: Date?) -> Reason? {
        if let left = leftResortAt, now.timeIntervalSince(left) >= outsideDuration { return .leftResort }
        if let last = lastMovement, now.timeIntervalSince(last) >= idleDuration,
           calendar.component(.hour, from: now) >= earliestHour {
            return .idleInAfternoon
        }
        return nil
    }
}

/// Gemessener Akkuverbrauch je Profil (Prozentpunkte pro Stunde), aus echten Tagen gemittelt.
nonisolated struct BatteryStats: Codable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Sendable {
        var hours = 0.0
        var percent = 0.0
        var perHour: Double? { hours >= 0.25 ? percent / hours : nil }
    }

    var entries: [PowerProfile: Entry] = [:]

    /// Ein Messabschnitt: Akkustand vorher/nachher (0…1), Dauer in s. Laden (Anstieg) wird ignoriert.
    mutating func record(profile: PowerProfile, from start: Double, to end: Double, duration: TimeInterval) {
        guard start >= 0, end >= 0, end <= start, duration > 60 else { return }
        entries[profile, default: Entry()].hours += duration / 3600
        entries[profile, default: Entry()].percent += (start - end) * 100
    }

    func perHour(_ profile: PowerProfile) -> Double? { entries[profile]?.perHour }
}
