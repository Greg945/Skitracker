import Foundation

/// Wie lange der Akku bei laufender Aufzeichnung noch reicht: aus dem Verbrauch von heute und dem, was für dieses Akku-Profil an
/// früheren Tagen gemessen wurde. iOS meldet den Akkustand teils nur in 5-%-Schritten, deshalb zählt am Anfang vor allem die Erfahrung.
nonisolated struct BatteryOutlook: Hashable, Sendable {
    struct Tuning: Sendable {
        /// Darunter schaltet sich ein iPhone in der Kälte manchmal schon ab, und für den Notruf soll etwas bleiben, %.
        var reserve = 10.0
        /// So viele Stunden zählen frühere Tage höchstens mit.
        var learnedHours = 2.0
        /// Ohne frühere Tage: so lange (h) und so viel (%) muss heute gemessen sein.
        var minHours = 1.0
        var minUsed = 3.0
        /// Weniger ist Messrauschen, % je Stunde.
        var minPerHour = 1.0
        /// Bis zu dieser Stunde soll der Akku reichen.
        var endOfDayHour = 17
        /// Gewarnt wird erst nach so vielen Stunden heute.
        var warnAfterHours = 0.5
    }

    /// Verbrauch, % je Stunde.
    var perHour: Double
    /// Dann ist nur noch die Reserve übrig, auf 10 min gerundet.
    var lastsUntil: Date
    /// Vor dem Ende des Skitags leer.
    var isTooShort: Bool

    /// - Parameters:
    ///   - level: Akkustand, 0…1
    ///   - used, hours: heute mit diesem Profil verbraucht (%) und gemessen (h)
    static func make(level: Double, used: Double, hours: Double, learned: BatteryStats.Entry?, now: Date,
                     calendar: Calendar = .current, tuning: Tuning = Tuning()) -> BatteryOutlook? {
        var allUsed = max(used, 0), allHours = max(hours, 0)
        if let learned, let rate = learned.perHour {
            let weight = min(learned.hours, tuning.learnedHours)
            allUsed += rate * weight
            allHours += weight
        } else if hours < tuning.minHours || used < tuning.minUsed {
            return nil
        }
        guard allHours > 0 else { return nil }
        let perHour = allUsed / allHours
        guard perHour >= tuning.minPerHour else { return nil }
        let left = max(level * 100 - tuning.reserve, 0) / perHour * 3600
        let until = Date(timeIntervalSinceReferenceDate: ((now + left).timeIntervalSinceReferenceDate / 600).rounded(.down) * 600)
        let end = calendar.date(bySettingHour: tuning.endOfDayHour, minute: 0, second: 0, of: now) ?? now
        return BatteryOutlook(perHour: perHour, lastsUntil: until, isTooShort: hours >= tuning.warnAfterHours && now < end && until < end)
    }
}
