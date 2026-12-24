import Foundation

/// „Ischgl komplett“: welche nummerierten Pisten des Skigebiets schon gefahren wurden, plus Abzeichen.
/// Gezählt werden nur Pisten mit Nummer (wie im Pistenplan); Skiwege und namenlose Wege nicht.
nonisolated struct PisteCollection: Sendable {
    /// Farbgruppe wie im Pistenplan.
    enum Level: String, CaseIterable, Sendable {
        case blue, red, black, route

        init?(_ d: PisteDifficulty) {
            switch d {
            case .novice, .easy: self = .blue
            case .intermediate: self = .red
            case .advanced, .expert: self = .black
            case .freeride, .extreme: self = .route
            case .unknown: return nil
            }
        }
    }

    struct Item: Hashable, Sendable, Identifiable {
        var key: String
        var ref: String
        var title: String
        var level: Level?
        var difficulty: PisteDifficulty
        var count: Int
        var id: String { key }
        var driven: Bool { count > 0 }
    }

    struct Badge: Hashable, Sendable, Identifiable {
        var id: String
        var title: String
        var detail: String
        var systemImage: String
        var achieved: Bool
        /// 0…1, wenn sinnvoll (z. B. 7 von 17 schwarzen Pisten).
        var progress: Double?
    }

    var items: [Item]
    var badges: [Badge]

    var drivenCount: Int { items.filter(\.driven).count }
    var progress: Double { items.isEmpty ? 0 : Double(drivenCount) / Double(items.count) }

    func items(_ level: Level) -> [Item] { items.filter { $0.level == level } }

    /// Die Pisten, die überall in der App als „Pisten des Skigebiets“ gezählt werden: mit Nummer, ohne
    /// Verbindungswege. Je Nummer der längste Weg.
    static func numberedPistes(of resort: Resort) -> [String: Piste] {
        var byKey: [String: Piste] = [:]
        for p in resort.pistes where !p.isArea && !p.isConnection {
            guard let ref = p.ref, !ref.isEmpty else { continue }
            if let old = byKey[p.groupKey], old.length >= p.length { continue }
            byKey[p.groupKey] = p
        }
        return byKey
    }

    /// Dieselbe Sammlung mit den Pisten des laufenden Skitags dazu, sonst gälten sie bis zum Beenden als „noch nicht gefahren“.
    /// Die Abzeichen bleiben, sie zählen fertige Tage.
    func adding(today counts: [String: Int]) -> PisteCollection {
        var out = self
        for i in out.items.indices { out.items[i].count += counts[out.items[i].key] ?? 0 }
        return out
    }

    init(resort: Resort, records: RecordBook) {
        // Eine Zeile je Pistennummer; Schwierigkeit vom längsten Weg der Gruppe.
        let byKey = Self.numberedPistes(of: resort)
        items = byKey.map { key, p in
            Item(key: key, ref: p.ref!, title: p.title, level: Level(p.difficulty), difficulty: p.difficulty,
                 count: records.pistes[key]?.count ?? 0)
        }
        .sorted { $0.ref.localizedStandardCompare($1.ref) == .orderedAscending }

        let items = self.items
        let drivenCount = items.filter(\.driven).count
        let progress = items.isEmpty ? 0 : Double(drivenCount) / Double(items.count)
        var badges: [Badge] = []
        badges.append(Badge(id: "first", title: "Erste Abfahrt", detail: "Die erste aufgezeichnete Abfahrt",
                            systemImage: "figure.skiing.downhill", achieved: records.runCount > 0))
        for (level, title, image) in [(Level.blue, "Alle blauen Pisten", "circle.fill"),
                                      (.red, "Alle roten Pisten", "circle.fill"),
                                      (.black, "Alle schwarzen Pisten", "diamond.fill")] {
            let all = byKey.values.filter { Level($0.difficulty) == level }
            guard !all.isEmpty else { continue }
            let done = items.filter { $0.level == level && $0.driven }.count
            badges.append(Badge(id: "all-\(level.rawValue)", title: title, detail: "\(done) von \(all.count)",
                                systemImage: image, achieved: done == all.count, progress: Double(done) / Double(all.count)))
        }
        badges.append(Badge(id: "complete", title: "\(resort.manifest.name) komplett",
                            detail: "\(drivenCount) von \(items.count) Pisten", systemImage: "checkmark.seal.fill",
                            achieved: !items.isEmpty && drivenCount == items.count, progress: progress))
        // Höchster Lift des Skigebiets
        if let top = resort.lifts.filter({ $0.topElevation != nil }).max(by: { $0.topElevation! < $1.topElevation! }) {
            let highest = resort.lifts.filter { ($0.topElevation ?? 0) >= top.topElevation! - 20 }
            let done = highest.contains { records.lifts[$0.groupKey] != nil }
            badges.append(Badge(id: "summit", title: "Ganz oben",
                                detail: "Mit dem höchsten Lift fahren (\(top.title), \(Int(top.topElevation!.rounded())) m)",
                                systemImage: "mountain.2.fill", achieved: done))
        }
        for region in resort.manifest.regions ?? [] {
            let done = resort.lifts.contains { region.contains($0) && records.lifts[$0.groupKey] != nil }
            badges.append(Badge(id: "region-\(region.id)", title: "Abstecher nach \(region.name)",
                                detail: "Einen Lift in \(region.name) nehmen", systemImage: "flag.fill", achieved: done))
        }
        let goal = 10_000.0
        badges.append(Badge(id: "descent-10k", title: "10.000 Höhenmeter",
                            detail: "\(Int(min(records.totalDescent, goal).rounded()).formatted()) von \(Int(goal).formatted()) m bergab",
                            systemImage: "arrow.down.right.circle.fill", achieved: records.totalDescent >= goal,
                            progress: min(records.totalDescent / goal, 1)))
        self.badges = badges
    }
}
