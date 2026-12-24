import Foundation

/// Alle Pisten mit Nummer im Vergleich, aus ihren Höhenprofilen. Eigene Fahrten braucht es dafür nicht.
nonisolated struct PisteRanking: Sendable {
    struct Entry: Identifiable, Hashable, Sendable {
        var id: String { key }
        var key: String
        var ref: String
        var title: String
        var difficulty: PisteDifficulty
        /// Längste durchgehende Abfahrt.
        var profile: PisteProfile
        /// Steilstes Stück über alle Stränge, Prozent auf 100 m.
        var steepest: Double
        var flatLength: Double { profile.flat.map { $0.upperBound - $0.lowerBound } ?? 0 }
        var drop: Double { profile.top - profile.bottom }
    }

    enum Order: String, CaseIterable, Sendable {
        case steepest, longest, drop, noFlat
    }

    var entries: [Entry]

    init(resort: Resort, terrain: (any ElevationModel)?) {
        let ways = Dictionary(grouping: resort.pistes, by: \.groupKey)
        entries = PisteCollection.numberedPistes(of: resort).compactMap { key, piste in
            let profiles = PisteProfile.all(for: ways[key] ?? [], terrain: terrain)
            guard let main = profiles.first else { return nil }
            return Entry(key: key, ref: piste.ref ?? "", title: piste.title, difficulty: piste.difficulty, profile: main,
                         steepest: profiles.map(\.steepest).max() ?? main.steepest)
        }
    }

    /// `noFlat`: nur Pisten ohne Flachstück, die längsten zuerst (fürs Snowboard).
    func sorted(by order: Order, level: PisteCollection.Level? = nil) -> [Entry] {
        let shown = entries.filter { (level == nil || PisteCollection.Level($0.difficulty) == level) && (order != .noFlat || $0.profile.flat == nil) }
        func value(_ e: Entry) -> Double {
            switch order {
            case .steepest: e.steepest
            case .longest, .noFlat: e.profile.length
            case .drop: e.drop
            }
        }
        return shown.sorted {
            let a = value($0), b = value($1)
            return a == b ? $0.ref.localizedStandardCompare($1.ref) == .orderedAscending : a > b
        }
    }
}
