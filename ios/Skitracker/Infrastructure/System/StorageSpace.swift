import Foundation

/// Freier Speicher am iPhone. Ist er voll, lässt sich ein Skitag nicht mehr sichern.
nonisolated enum StorageSpace {
    /// Darunter warnt „Heute“, Bytes.
    static let low = ReadinessCheck.StorageLimits.low
    /// Darunter werden keine Rohdaten mehr mitgeschrieben, der Platz gehört dem Skitag selbst, Bytes.
    static let critical = ReadinessCheck.StorageLimits.critical

    /// Was iOS für Wichtiges freimachen kann (Zwischenspeicher anderer Apps schon abgezogen), nil = unbekannt.
    static func available(at url: URL = .documentsDirectory) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return nil }
        return free
    }

    /// Hinweis für „Heute“, nil = genug Platz oder unbekannt.
    static func warning(available: Int64?) -> String? {
        guard let available, available < low else { return nil }
        let size = available.formatted(.byteCount(style: .file, allowedUnits: .mb))
        return available < critical
            ? String(localized: "Nur noch \(size) Speicher frei. Lösche etwas, sonst lässt sich der Skitag nicht sichern. Rohdaten werden nicht mitgeschrieben.")
            : String(localized: "Nur noch \(size) Speicher frei. Schaff vor dem Skitag etwas Platz.")
    }
}
