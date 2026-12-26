import Foundation

/// Eine Notrufnummer. Die des Skigebiets stehen im Paket (`emergency` im Manifest).
nonisolated struct EmergencyContact: Codable, Hashable, Sendable, Identifiable {
    var title: String
    var number: String
    /// Teilgebiet, für das sie zuständig ist (`ResortManifest.Region.id`); nil = Hauptgebiet.
    var region: String?

    var id: String { number }
    var url: URL? { URL(string: "tel:" + number.filter { $0.isNumber || $0 == "+" }) }

    /// Gilt überall in den Alpen bzw. je Land.
    static let general = [
        EmergencyContact(title: "Euronotruf", number: "112"),
        EmergencyContact(title: "Bergrettung Österreich", number: "140"),
        EmergencyContact(title: "Rega Schweiz", number: "1414", region: "samnaun"),
    ]
}

/// Beschreibt eine Stelle so, wie man sie am Telefon durchgibt: Piste, Abstand zur nächsten Liftstation, Höhe, Koordinaten.
/// Rechnet nur mit dem Skigebiets-Paket, geht also ohne Netz.
nonisolated struct EmergencyLocator: Sendable {
    struct Place: Hashable, Sendable {
        /// „Auf Piste 12“ oder „80 m neben Piste 12“; nil = keine Piste in der Nähe.
        var piste: String?
        /// „250 m nordöstlich der Bergstation B3 Idjochbahn“; nil = weit weg vom Skigebiet.
        var station: String?
        /// Teilgebiet des nächsten Lifts (nil = Hauptgebiet).
        var region: String?
    }

    /// Bis hier gilt man als auf der Piste (Abstand zur Mittellinie), bis `nearPiste` als daneben, m.
    static let onPiste = 40.0
    static let nearPiste = 300.0
    static let nearStation = 3000.0

    private struct Station: Sendable { var point: GeoPoint; var title: String; var region: String? }

    private let pistes: [Piste]
    private let index: SpatialIndex
    private let stations: [Station]
    private let contacts: [EmergencyContact]

    init(resort: Resort) {
        pistes = resort.pistes.filter { !$0.isArea && $0.line.count >= 2 }
        index = SpatialIndex(lines: pistes.map(\.line), cellSize: 100)
        contacts = resort.manifest.emergency ?? []
        stations = resort.lifts.filter { $0.line.count >= 2 }.flatMap { lift in
            let region = resort.manifest.regions?.first { $0.contains(lift) }?.id
            return [Station(point: lift.line[0], title: "Talstation \(lift.title)", region: region),
                    Station(point: lift.line[lift.line.count - 1], title: "Bergstation \(lift.title)", region: region)]
        }
    }

    func place(at p: GeoPoint) -> Place {
        var place = Place()
        let hits = index.query(p, radius: Self.nearPiste)
        // Am Telefon hilft eine Nummer mehr als ein Weg ohne Namen, der ein paar Meter näher liegt.
        let named = hits.filter { pistes[$0.line].ref?.isEmpty == false || pistes[$0.line].name?.isEmpty == false }
        if let hit = named.min(by: { $0.distance < $1.distance }) {
            let title = pistes[hit.line].title
            let name = title.hasPrefix("Piste") ? title : "Piste \(title)"
            place.piste = hit.distance <= Self.onPiste ? "Auf \(name)" : "\(Self.rounded(hit.distance)) m neben \(name)"
        }
        if let (station, distance) = stations.map({ ($0, GeoMath.distance($0.point, p)) }).min(by: { $0.1 < $1.1 }), distance <= Self.nearStation {
            place.region = station.region
            place.station = distance < 30 ? "Bei der \(station.title)"
                : "\(Self.rounded(distance)) m \(Self.direction(GeoMath.bearing(from: station.point, to: p))) der \(station.title)"
        }
        return place
    }

    /// Zuständige Pistenrettung zuerst, danach die allgemeinen Nummern des Landes.
    func contacts(for place: Place?) -> [EmergencyContact] {
        Self.sorted(contacts, region: place?.region) + Self.sorted(EmergencyContact.general, region: place?.region)
    }

    private static func sorted(_ list: [EmergencyContact], region: String?) -> [EmergencyContact] {
        // 112 geht in jedem Netz und bleibt vorn.
        let rank = { (c: EmergencyContact) in c.number == "112" ? 0 : c.region == region ? 1 : 2 }
        return list.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    private static func rounded(_ meters: Double) -> Int { max(10, Int((meters / 10).rounded()) * 10) }

    static func direction(_ bearing: Double) -> String {
        let names = ["nördlich", "nordöstlich", "östlich", "südöstlich", "südlich", "südwestlich", "westlich", "nordwestlich"]
        return names[Int((bearing / 45).rounded()) % 8]
    }

    /// „46.98065, 10.31652“, mit Punkt, damit man es überall eingeben kann.
    static func decimal(_ p: GeoPoint) -> String {
        String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"), p.latitude, p.longitude)
    }

    /// Grad, Minuten, Sekunden: so fragen Leitstellen und Hubschrauber oft danach.
    static func degrees(_ p: GeoPoint) -> String {
        func text(_ v: Double, _ positive: String, _ negative: String) -> String {
            let tenths = Int((abs(v) * 36_000).rounded())
            let d = tenths / 36_000, m = tenths % 36_000 / 600, s = Double(tenths % 600) / 10
            return String(format: "%d° %02d′ %04.1f″ ", locale: Locale(identifier: "de_AT"), d, m, s) + (v >= 0 ? positive : negative)
        }
        return text(p.latitude, "N", "S") + ", " + text(p.longitude, "O", "W")
    }

    /// Ab diesem Alter (s) gilt der Standort als veraltet.
    static let staleAfter: TimeInterval = 10 * 60

    /// Fertige Nachricht zum Verschicken. `age`: Alter eines veralteten Standorts, damit ihn niemand für den jetzigen hält.
    static func message(at p: GeoPoint, place: Place?, altitude: Double?, accuracy: Double?, time: Date,
                        age: String? = nil) -> String {
        let link = String(format: "https://maps.apple.com/?ll=%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), p.latitude, p.longitude)
        var lines = ["Mein Standort um \(time.clockTime)\(age.map { " (vor \($0))" } ?? ""):"]
        lines += [place?.piste, place?.station].compactMap { $0 }
        if let altitude { lines.append("Höhe etwa \(Int(altitude.rounded())) m") }
        lines.append(decimal(p) + (accuracy.map { " (± \(Int($0.rounded())) m)" } ?? ""))
        lines.append(link)
        return lines.joined(separator: "\n")
    }
}
