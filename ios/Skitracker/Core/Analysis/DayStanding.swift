import Foundation

/// Wie ein Skitag zu den anderen Tagen desselben Winters steht, nach Höhenmetern bergab.
nonisolated struct DayStanding: Hashable, Sendable {
    /// So viele andere Tage braucht es, vorher sagt ein Rang nichts.
    static let minOthers = 2
    /// Kleinere Unterschiede zum Schnitt heißen „wie dein Schnitt“.
    static let similar = 0.05

    /// 1 = der Tag mit den meisten Höhenmetern.
    var rank: Int
    var count: Int
    /// Abweichung vom Schnitt der anderen Tage, 0,2 = 20 % mehr.
    var change: Double

    /// `others`: Höhenmeter der anderen Tage. Tage ohne Abfahrt zählen nicht.
    init?(descent: Double, others: [Double]) {
        let others = others.filter { $0 > 0 }
        guard descent > 0, others.count >= Self.minOthers else { return nil }
        rank = others.count { $0 > descent } + 1
        count = others.count + 1
        change = descent / (others.reduce(0, +) / Double(others.count)) - 1
    }

    var text: String {
        let place = rank == 1 ? String(localized: "Meiste Höhenmeter von \(count) Tagen") : String(localized: "Rang \(rank) von \(count) Tagen")
        let percent = Int((abs(change) * 100).rounded())
        if abs(change) < Self.similar { return place + " · " + String(localized: "wie dein Schnitt") }
        return place + " · " + (change > 0 ? String(localized: "\(percent) % über deinem Schnitt") : String(localized: "\(percent) % unter deinem Schnitt"))
    }
}
