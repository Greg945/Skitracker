import Foundation

/// Liest das Ablaufdatum aus `embedded.mobileprovision` (beim Signieren mit Sideloadly ins App-Paket
/// gelegt). Mit kostenloser Apple-ID läuft es nach 7 Tagen ab; danach startet die App nicht mehr.
///
/// Die Datei ist eine CMS-Signatur um eine XML-Plist. Statt die Signatur zu prüfen, wird die Plist
/// einfach herausgeschnitten: Für den Hinweis reicht das.
nonisolated struct ProvisioningProfile: Hashable, Sendable {
    var name: String?
    var teamName: String?
    var creationDate: Date?
    var expirationDate: Date

    init(name: String? = nil, teamName: String? = nil, creationDate: Date? = nil, expirationDate: Date) {
        self.name = name
        self.teamName = teamName
        self.creationDate = creationDate
        self.expirationDate = expirationDate
    }

    init?(data: Data) {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let expiration = plist["ExpirationDate"] as? Date else { return nil }
        self.init(name: plist["Name"] as? String, teamName: plist["TeamName"] as? String,
                  creationDate: plist["CreationDate"] as? Date, expirationDate: expiration)
    }

    /// Ganze Tage bis zum Ablauf (0 = heute, negativ = abgelaufen).
    func daysLeft(now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                to: calendar.startOfDay(for: expirationDate)).day ?? 0
    }

    /// Ab so vielen Tagen vorher wird gewarnt.
    static let warnDays = 2

    func needsWarning(now: Date = .now, calendar: Calendar = .current) -> Bool {
        daysLeft(now: now, calendar: calendar) <= Self.warnDays
    }
}
