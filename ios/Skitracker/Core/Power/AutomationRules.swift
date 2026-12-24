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

/// Wo und wann der Auto-Start auslöst.
///
/// Der Kreis um das ganze Skigebiet taugt dafür nicht: Wer im Ort übernachtet, verlässt ihn nie, und bei der Anreise liefe die
/// Aufzeichnung schon im Auto. Deshalb kleine Zonen, die man jeden Abend verlässt.
nonisolated struct AutoStartRule: Sendable {
    static let stationRadius = 200.0
    static let hubRadius = 700.0
    /// So viele Liftstationen im Umkreis von `hubReach` m machen einen Ort am Berg zum Drehkreuz.
    static let hubStations = 5
    static let hubReach = 500.0
    static let hubDistance = 2000.0
    /// Drehkreuze liegen mindestens so viel höher als die tiefste Talstation, m.
    static let hubHeight = 800.0

    /// Nur zu Zeiten, in denen man losfährt (Stunde, Ortszeit).
    var hours = 7...15
    var calendar = Calendar.current

    /// Talstationen in den Orten und als zweite Chance die Drehkreuze am Berg (in Ischgl Idalp und Alp Trida): Kleine Zonen meldet
    /// iOS nicht immer, an einem Drehkreuz ist man dagegen lange und mit großem Abstand zum Tal.
    static func zones(for resort: Resort) -> [ResortRegion] {
        let valley = WayHome.Base.allCases.flatMap { WayHome.valleyStations($0, resort) }
        var out = valley.enumerated().map { ResortRegion(id: "\(resort.id).valley.\($0.offset)", center: $0.element, radius: stationRadius) }

        let lowest = resort.lifts.compactMap(\.bottomElevation).min() ?? 0
        let ends = resort.lifts.flatMap { lift -> [(point: GeoPoint, elevation: Double)] in
            guard let a = lift.line.first, let b = lift.line.last, let lo = lift.bottomElevation, let hi = lift.topElevation else { return [] }
            return [(a, lo), (b, hi)]
        }
        let candidates = ends.filter { $0.elevation >= lowest + hubHeight }
            .map { end in (point: end.point, count: ends.count { GeoMath.distance($0.point, end.point) < hubReach }) }
            .filter { $0.count >= hubStations }
            .sorted { $0.count > $1.count }
        var hubs: [GeoPoint] = []
        for c in candidates where hubs.count < 4 && hubs.allSatisfy({ GeoMath.distance($0, c.point) > hubDistance }) { hubs.append(c.point) }
        out += hubs.enumerated().map { ResortRegion(id: "\(resort.id).hub.\($0.offset)", center: $0.element, radius: hubRadius) }
        return out
    }

    /// Höchstens einmal am Tag, und nicht, wenn heute schon ein Skitag aufgezeichnet wurde.
    func shouldTrigger(at now: Date, lastTrigger: Date?, lastDayStart: Date?) -> Bool {
        guard hours.contains(calendar.component(.hour, from: now)) else { return false }
        return [lastTrigger, lastDayStart].allSatisfy { $0.map { !calendar.isDate($0, inSameDayAs: now) } ?? true }
    }
}

/// Wann ein laufender Skitag automatisch endet: nach dem Verlassen des Skigebiets oder am späten
/// Nachmittag nach langer Ruhe (Hotel, Après-Ski). Rein, damit testbar.
nonisolated struct AutoStopRule: Sendable {
    /// Ab dieser Uhrzeit (Stunde, Ortszeit) darf lange Ruhe den Tag beenden.
    var earliestHour = 15
    /// So lange Stillstand (s) beendet den Tag am Nachmittag.
    var idleDuration: TimeInterval = 45 * 60
    /// Am Berg beendet Ruhe den Tag erst ab dieser Stunde: Nach der Hütte kommt noch die Talabfahrt.
    var earliestHourOnMountain = 19
    /// So lange (s) außerhalb des Skigebiets beendet den Tag.
    var outsideDuration: TimeInterval = 20 * 60
    var calendar = Calendar.current

    /// So lange Stillstand (s) am Abend oder in der Nacht heißt: Der Tag wurde vergessen. Gilt auch bei ausgeschaltetem Auto-Stopp.
    var forgottenDuration: TimeInterval = 4 * 3600
    var eveningHour = 18
    var morningHour = 6

    enum Reason: String, Sendable { case leftResort, idleInAfternoon, forgotten }

    /// Der Tag läuft noch, obwohl längst niemand mehr fährt.
    func isForgotten(now: Date, lastMovement: Date) -> Bool {
        let hour = calendar.component(.hour, from: now)
        return now.timeIntervalSince(lastMovement) >= forgottenDuration && (hour >= eveningHour || hour < morningHour)
    }

    /// - Parameters:
    ///   - lastMovement: letzte Bewegung (Geschwindigkeit über Stillstand)
    ///   - leftResortAt: seit wann man außerhalb des Skigebiets ist (nil = drin)
    ///   - onMountain: noch oben, also nicht im Ort (`ValleyLevel`)
    func shouldStop(now: Date, lastMovement: Date?, leftResortAt: Date?, onMountain: Bool = false) -> Reason? {
        if let left = leftResortAt, now.timeIntervalSince(left) >= outsideDuration { return .leftResort }
        if let last = lastMovement, now.timeIntervalSince(last) >= idleDuration,
           calendar.component(.hour, from: now) >= (onMountain ? earliestHourOnMountain : earliestHour) {
            return .idleInAfternoon
        }
        return nil
    }
}

/// Ob man noch am Berg ist oder schon im Ort: verglichen mit der nächsten Talstation, denn Samnaun liegt rund 400 m höher als Ischgl.
nonisolated struct ValleyLevel: Sendable {
    /// So viel höher als die Talstation ist man am Berg, m.
    static let margin = 200.0
    var stations: [(point: GeoPoint, elevation: Double)]

    init(stations: [(point: GeoPoint, elevation: Double)]) { self.stations = stations }

    init(resort: Resort) {
        stations = WayHome.Base.allCases.flatMap(\.liftKeys).compactMap { key in
            resort.lifts.filter { $0.groupKey == key }.compactMap { lift in
                lift.line.first.flatMap { p in lift.bottomElevation.map { (point: p, elevation: $0) } }
            }.min { $0.elevation < $1.elevation }
        }
    }

    func isOnMountain(_ p: GeoPoint, altitude: Double) -> Bool {
        guard let nearest = stations.min(by: { GeoMath.distance($0.point, p) < GeoMath.distance($1.point, p) }) else { return false }
        return altitude > nearest.elevation + Self.margin
    }
}

/// Gemessener Akkuverbrauch (Prozentpunkte pro Stunde), aus echten Tagen gemittelt.
/// Schlüssel: Rohwert des Profils, bei „Benutzerdefiniert“ zusätzlich je Plan („custom:<Fingerabdruck>“),
/// damit jeder eigene Plan seinen eigenen Wert hat (FUSION_PLAN 3.6). Dazu die Rechenzeit der Fusion.
nonisolated struct BatteryStats: Codable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Sendable {
        var hours = 0.0
        var percent = 0.0
        var perHour: Double? { hours >= 0.25 ? percent / hours : nil }
    }

    var entries: [String: Entry] = [:]
    /// Rechenzeit der Fusion (s) und Anzahl Rechnungen
    var fusionSeconds = 0.0
    var fusionRuns = 0

    init() {}

    /// Schlüssel für ein Profil bzw. einen eigenen Plan.
    static func key(profile: PowerProfile, plan: SensorPlan? = nil) -> String {
        if profile == .custom, let plan { return "custom:" + plan.fingerprint }
        return profile.rawValue
    }

    /// Ein Messabschnitt: Akkustand vorher/nachher (0…1), Dauer in s. Laden (Anstieg) wird ignoriert.
    mutating func record(key: String, from start: Double, to end: Double, duration: TimeInterval) {
        guard start >= 0, end >= 0, end <= start, duration > 60 else { return }
        entries[key, default: Entry()].hours += duration / 3600
        entries[key, default: Entry()].percent += (start - end) * 100
    }

    mutating func record(profile: PowerProfile, from start: Double, to end: Double, duration: TimeInterval) {
        record(key: profile.rawValue, from: start, to: end, duration: duration)
    }

    func perHour(_ profile: PowerProfile, plan: SensorPlan? = nil) -> Double? {
        entries[Self.key(profile: profile, plan: plan)]?.perHour
    }

    mutating func recordFusion(seconds: Double) {
        guard seconds > 0 else { return }
        fusionSeconds += seconds
        fusionRuns += 1
    }

    /// Mittlere Rechenzeit einer Fusion (s).
    var averageFusionSeconds: Double? { fusionRuns > 0 ? fusionSeconds / Double(fusionRuns) : nil }

    /// Tolerant: ältere Daten hatten `entries` nach `PowerProfile` (als Liste Schlüssel, Wert, …).
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let dict = try? c.decode([String: Entry].self, forKey: .entries) {
            entries = dict
        } else if let old = try? c.decode([PowerProfile: Entry].self, forKey: .entries) {
            entries = Dictionary(uniqueKeysWithValues: old.map { ($0.key.rawValue, $0.value) })
        }
        fusionSeconds = ((try? c.decodeIfPresent(Double.self, forKey: .fusionSeconds)) ?? nil) ?? 0
        fusionRuns = ((try? c.decodeIfPresent(Int.self, forKey: .fusionRuns)) ?? nil) ?? 0
    }
}
