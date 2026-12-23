import Foundation

/// Lawinenstufe laut Lawinenwarndienst Tirol (CAAMLv6, CC BY 4.0), unverändert wiedergegeben.
nonisolated struct AvalancheBulletin: Codable, Hashable, Sendable {
    enum Level: Int, Codable, Comparable, Sendable {
        case low = 1, moderate, considerable, high, veryHigh

        init?(caaml: String) {
            switch caaml {
            case "low": self = .low
            case "moderate": self = .moderate
            case "considerable": self = .considerable
            case "high": self = .high
            case "very_high": self = .veryHigh
            default: return nil
            }
        }

        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

        var title: String {
            switch self {
            case .low: String(localized: "gering")
            case .moderate: String(localized: "mäßig")
            case .considerable: String(localized: "erheblich")
            case .high: String(localized: "groß")
            case .veryHigh: String(localized: "sehr groß")
            }
        }
    }

    /// Eine Stufe für einen Höhenbereich, m; nil = nach oben bzw. unten offen.
    struct Rating: Codable, Hashable, Sendable {
        var level: Level
        var above: String?
        var below: String?
    }

    var region: String
    var ratings: [Rating]
    var validFrom: Date
    var validUntil: Date
    var fetched: Date

    /// Region der Silvretta Arena auf Tiroler Seite.
    static let regionID = "AT-07-12"
    static let feed = URL(string: "https://static.avalanche.report/bulletins/latest/AT-07_de_CAAMLv6.json")!
    static let page = URL(string: "https://lawinen.report")!
    static let attribution = "Lawinenwarndienst des Landes Tirol (CC BY 4.0)"

    var highest: Level? { ratings.map(\.level).max() }
    func isValid(at now: Date) -> Bool { validFrom <= now && now < validUntil }

    /// „Stufe 2 (mäßig) über 2000 m, darunter 1 (gering)“
    var text: String {
        guard let top = highest else { return "" }
        let name = String(localized: "Stufe \(top.rawValue) (\(top.title))")
        guard Set(ratings.map(\.level)).count > 1, let main = ratings.first(where: { $0.level == top }) else { return name }
        let other = ratings.filter { $0.level != top }.map(\.level).max()
        if let above = main.above {
            let place = String(localized: "\(name) über \(Self.height(above))")
            return other.map { String(localized: "\(place), darunter \($0.rawValue)") } ?? place
        }
        if let below = main.below {
            let place = String(localized: "\(name) unter \(Self.height(below))")
            return other.map { String(localized: "\(place), darüber \($0.rawValue)") } ?? place
        }
        return name
    }

    private static func height(_ s: String) -> String { s == "treeline" ? String(localized: "der Waldgrenze") : "\(s) m" }

    private struct Raw: Decodable {
        struct Bulletin: Decodable {
            struct Region: Decodable { var name: String?; var regionID: String }
            struct Time: Decodable { var startTime: String; var endTime: String }
            struct Danger: Decodable {
                struct Elevation: Decodable { var upperBound: String?; var lowerBound: String? }
                var mainValue: String
                var elevation: Elevation?
                var validTimePeriod: String?
            }
            var regions: [Region]
            var validTime: Time
            var dangerRatings: [Danger]?
        }
        var bulletins: [Bulletin]
    }

    static func parse(_ data: Data, region id: String = regionID, fetched: Date) throws -> AvalancheBulletin? {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        let iso = ISO8601DateFormatter()
        for b in raw.bulletins {
            guard let region = b.regions.first(where: { $0.regionID == id }),
                  let from = iso.date(from: b.validTime.startTime), let until = iso.date(from: b.validTime.endTime) else { continue }
            // Vor- und Nachmittag können sich unterscheiden: jede Höhe mit ihrer höchsten Stufe.
            var ratings: [Rating] = []
            for d in b.dangerRatings ?? [] {
                guard let level = Level(caaml: d.mainValue) else { continue }
                let new = Rating(level: level, above: d.elevation?.lowerBound, below: d.elevation?.upperBound)
                if let i = ratings.firstIndex(where: { $0.above == new.above && $0.below == new.below }) {
                    ratings[i].level = max(ratings[i].level, level)
                } else {
                    ratings.append(new)
                }
            }
            guard !ratings.isEmpty else { continue }
            return AvalancheBulletin(region: region.name ?? id, ratings: ratings, validFrom: from, validUntil: until, fetched: fetched)
        }
        return nil
    }
}
