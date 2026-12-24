import Foundation

/// „Startklar?“: Ob ein Skitag morgen vollständig aufgezeichnet würde. Reine Bewertung, die Werte sammelt die Ansicht.
nonisolated struct ReadinessCheck: Equatable, Sendable {
    struct Input: Equatable, Sendable {
        enum Location: Sendable { case notAsked, denied, whenInUse, always }
        var location = Location.always
        var preciseLocation = true
        /// nil = noch nicht gefragt.
        var notifications: Bool? = true
        /// Bewegungs-Coprozessor abgelehnt.
        var motionDenied = false
        /// Bytes; nil = unbekannt.
        var freeSpace: Int64?
        /// Tage bis zum Ablauf der Signatur; nil = kein Profil.
        var signatureDays: Int?
        /// 0–1; nil = unbekannt.
        var battery: Double?
        var isCharging = false
        var lowPowerMode = false
        var replayMode = false
        var walkingTest = false
        var hasMap = true
        /// Es gibt Skitage und die letzte Kopie außerhalb der App ist zu alt.
        var needsExport = false
    }

    enum Level: Int, Comparable, Sendable {
        case good, hint, problem
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    enum Topic: String, CaseIterable, Sendable { case location, mode, storage, map, signature, battery, notifications, motion, restart, backup }

    struct Item: Identifiable, Equatable, Sendable {
        var topic: Topic
        var level: Level
        var id: Topic { topic }
    }

    /// Immer alle Punkte: Probleme zuerst, dann Hinweise.
    let items: [Item]

    var worst: Level { items.map(\.level).max() ?? .good }

    /// Weniger Tage Signatur sind ein Problem: Am Abend davor zählt, ob die App morgen noch startet.
    static let signatureLimit = 2
    /// Reicht bei Kälte kaum für einen Skitag.
    static let lowBattery = 0.7

    init(_ i: Input) {
        func level(_ topic: Topic) -> Level {
            switch topic {
            case .location:
                switch i.location {
                case .denied: .problem
                case .notAsked: .hint
                case .whenInUse, .always: i.preciseLocation ? .good : .problem
                }
            case .mode: i.replayMode || i.walkingTest ? .problem : .good
            case .storage: Self.level(i.freeSpace, problem: StorageLimits.critical, hint: StorageLimits.low)
            case .map: i.hasMap ? .good : .problem
            case .signature: Self.level(i.signatureDays, problem: Self.signatureLimit, hint: Self.signatureLimit + 1)
            case .battery: i.isCharging || (i.battery ?? 1) >= Self.lowBattery && !i.lowPowerMode ? .good : .hint
            case .notifications: i.notifications == true ? .good : .hint
            case .motion: i.motionDenied ? .hint : .good
            case .restart: i.location == .always ? .good : .hint
            case .backup: i.needsExport ? .hint : .good
            }
        }
        let all: [Item] = Topic.allCases.map { Item(topic: $0, level: level($0)) }
        // Innerhalb einer Stufe bleibt die Reihenfolge der Themen.
        items = [Level.problem, .hint, .good].flatMap { wanted in all.filter { $0.level == wanted } }
    }

    /// Unter der jeweiligen Grenze; unbekannt gilt als gut.
    private static func level<T: Comparable>(_ value: T?, problem: T, hint: T) -> Level {
        guard let value else { return .good }
        return value < problem ? .problem : value < hint ? .hint : .good
    }

    /// Freier Speicher, Bytes. Auch für den Hinweis auf „Heute“ (`StorageSpace`).
    enum StorageLimits {
        static let low: Int64 = 300_000_000
        static let critical: Int64 = 100_000_000
    }
}
