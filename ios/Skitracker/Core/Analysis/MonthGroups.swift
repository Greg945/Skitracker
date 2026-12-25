import Foundation

/// Skitage nach Monaten, damit die Liste nach einem langen Winter überschaubar bleibt. Reihenfolge wie übergeben.
nonisolated struct MonthGroup<Item>: Identifiable {
    /// Erster Tag des Monats.
    var id: Date
    var items: [Item]

    static func groups(_ items: [Item], calendar: Calendar = .current, date: (Item) -> Date) -> [MonthGroup] {
        var out: [MonthGroup] = []
        for item in items {
            let day = date(item)
            let month = calendar.dateInterval(of: .month, for: day)?.start ?? day
            if out.last?.id == month { out[out.count - 1].items.append(item) } else { out.append(MonthGroup(id: month, items: [item])) }
        }
        return out
    }
}
