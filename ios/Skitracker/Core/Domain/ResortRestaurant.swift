import Foundation

/// Was man über eine Hütte wissen will, bevor man hinfährt: Stimmung, Zeiten und Speisekarte (`<id>.restaurants.json`,
/// Format in `docs/formats.md`). Name und Ort stehen im `ResortPlace` mit derselben `id`.
nonisolated struct ResortRestaurant: Decodable, Identifiable, Sendable {
    var id: String
    var summary: String
    var service: [Service]?
    /// nil = dazu wurde nichts gefunden.
    var mood: Mood?
    /// Woran die Stimmung festgemacht ist.
    var moodNote: String?
    var season: String?
    var hours: String?
    /// Warme Küche.
    var kitchen: String?
    var phone: String?
    var web: String?
    /// Seite, von der die Angaben stammen.
    var source: String
    /// Wofür das Haus wirbt, ohne Preise.
    var specialties: [String]?
    /// nil = keine Karte gefunden, weder beim Haus noch auf Fotos.
    var menu: Menu?

    enum Service: String, Decodable, Sendable { case table, `self` }
    enum Mood: String, Decodable, Sendable { case calm, lively, party }

    struct Menu: Decodable, Sendable {
        var url: String
        var currency: String
        var note: String
        var sections: [Section]
        /// So viele Euro zählt eine Einheit von `currency`: der Kurs, oder 1 (auch ohne Angabe), wenn das Haus in Euro dieselben Zahlen verlangt.
        var euro: Double?
        /// Jahr des ältesten Fotos, wenn die Karte aus Fotos in Google Maps abgelesen ist. nil = Karte des Hauses als PDF.
        var photos: Int?

        var euroRate: Double { euro ?? 1 }
    }

    struct Section: Decodable, Sendable {
        var title: String
        var items: [Dish]
        var isForKids: Bool { title.hasPrefix("Kinder") }
    }

    struct Dish: Decodable, Sendable {
        var name: String
        var price: Double?
        var note: String?
    }

    struct File: Decodable, Sendable {
        var asOf: String
        var restaurants: [ResortRestaurant]
    }

    var dishes: [Dish] { (menu?.sections ?? []).flatMap(\.items) }

    /// Günstigstes Schnitzel mit Pommes auf der Karte, ohne Kinderteller. nil = keins bekannt.
    var schnitzel: Dish? {
        (menu?.sections ?? []).filter { !$0.isForKids }.flatMap(\.items)
            .filter { $0.price != nil && $0.name.containsIgnoringCase("Schnitzel") && "\($0.name) \($0.note ?? "")".containsIgnoringCase("Pommes") }
            .min { ($0.price ?? 0) < ($1.price ?? 0) }
    }

    /// Schnitzelindex: Preis von `schnitzel` in Euro, damit sich Häuser in Österreich und der Schweiz vergleichen lassen.
    var schnitzelIndex: Double? {
        guard let menu, let price = schnitzel?.price else { return nil }
        return price * menu.euroRate
    }

    /// „32 €“, umgerechnet und gerundet „ca. 35 €“.
    var schnitzelIndexText: String? {
        guard let menu, let index = schnitzelIndex else { return nil }
        return menu.euroRate == 1 ? Self.price(index, "EUR") : "ca. \(Self.price(index.rounded(), "EUR"))"
    }

    /// Gerichte zur Suche. Groß- und Kleinschreibung zählt nicht.
    func dishes(matching query: String) -> [Dish] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? [] : dishes.filter { $0.name.containsIgnoringCase(q) }
    }

    /// Passt das Haus zur Suche, über den Namen, ein Gericht oder eine Spezialität?
    func matches(_ query: String, name: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || name.containsIgnoringCase(q) || (specialties ?? []).contains { $0.containsIgnoringCase(q) } || !dishes(matching: q).isEmpty
    }

    /// „21 €“, „8,50 €“, „9,50 CHF“.
    static func price(_ value: Double, _ currency: String) -> String {
        let cents = Int((value * 100).rounded()), rest = cents % 100
        let number = rest == 0 ? "\(cents / 100)" : "\(cents / 100),\(rest < 10 ? "0" : "")\(rest)"
        return "\(number) \(currency == "EUR" ? "€" : currency)"
    }
}

private nonisolated extension String {
    func containsIgnoringCase(_ other: String) -> Bool { range(of: other, options: .caseInsensitive) != nil }
}

/// Welche Häuser die Liste zeigt und in welcher Reihenfolge.
nonisolated struct RestaurantList: Sendable {
    enum Filter: Hashable, Sendable {
        case all, menu, party, calm

        func accepts(_ r: ResortRestaurant) -> Bool {
            switch self {
            case .all: true
            case .menu: r.menu != nil
            case .party: r.mood == .party || r.mood == .lively
            case .calm: r.mood == .calm
            }
        }
    }

    enum Sort: Hashable, Sendable { case nearest, schnitzel }

    struct Entry: Identifiable, Sendable {
        var place: ResortPlace
        var restaurant: ResortRestaurant
        /// Luftlinie in m; nil außerhalb des Skigebiets.
        var distance: Double?
        var id: String { place.id }
    }

    /// Passende Häuser; nach Schnitzelindex die ohne bekannten Preis am Ende. Bei Gleichstand das nächste, dann nach Name.
    static func entries(places: [ResortPlace], restaurants: [String: ResortRestaurant], filter: Filter, sort: Sort, query: String, from me: GeoPoint?) -> [Entry] {
        places.compactMap { place -> Entry? in
            guard let r = restaurants[place.id], filter.accepts(r), r.matches(query, name: place.title) else { return nil }
            return Entry(place: place, restaurant: r, distance: me.map { GeoMath.distance($0, place.point) })
        }
        .sorted { a, b in
            if sort == .schnitzel {
                let x = a.restaurant.schnitzelIndex ?? .infinity, y = b.restaurant.schnitzelIndex ?? .infinity
                if x != y { return x < y }
            }
            if let x = a.distance, let y = b.distance, x != y { return x < y }
            return a.place.title.localizedStandardCompare(b.place.title) == .orderedAscending
        }
    }
}
