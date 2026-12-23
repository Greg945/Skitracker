import Foundation

/// Pisten-Fortschritt wie „34 % · 109 von 322 Pisten · noch 52 bis 50 %“ (nach Nieve, Gregs Wunsch vom 20.12.2026).
extension PisteCollection {
    struct LevelProgress: Sendable, Hashable, Identifiable {
        var level: Level
        var done: Int
        var total: Int
        var id: Level { level }
        var progress: Double { total > 0 ? Double(done) / Double(total) : 0 }
    }

    struct Milestone: Sendable, Hashable {
        /// Nächste Schwelle (0,25 / 0,5 / 0,75 / 1).
        var target: Double
        /// Wie viele Pisten bis dahin fehlen.
        var missing: Int
    }

    static let milestones = [0.1, 0.25, 0.5, 0.75, 1.0]

    /// Fortschritt je Farbe in Pistenplan-Reihenfolge (blau, rot, schwarz, Route), leere Farben weggelassen.
    var levels: [LevelProgress] {
        Level.allCases.compactMap { level in
            let all = items(level)
            guard !all.isEmpty else { return nil }
            return LevelProgress(level: level, done: all.filter(\.driven).count, total: all.count)
        }
    }

    /// Nächste Schwelle, die noch nicht erreicht ist; nil, wenn alles gefahren ist.
    var nextMilestone: Milestone? {
        guard !items.isEmpty else { return nil }
        for target in Self.milestones where progress < target {
            let needed = Int((target * Double(items.count)).rounded(.up))
            return Milestone(target: target, missing: max(1, needed - drivenCount))
        }
        return nil
    }

    /// Nächstgelegene noch nicht gefahrene Piste (Abstand zum nächsten Punkt ihrer Linie).
    func nearestUndriven(to point: GeoPoint, resort: Resort, levels allowed: Set<Level> = Set(Level.allCases),
                         excluding closed: Set<String> = []) -> (item: Item, distance: Double)? {
        var best: (Item, Double)?
        let open = Dictionary(uniqueKeysWithValues: items.filter { !$0.driven && !closed.contains($0.key) && ($0.level.map(allowed.contains) ?? false) }.map { ($0.key, $0) })
        guard !open.isEmpty else { return nil }
        for piste in resort.pistes where !piste.isArea {
            guard let item = open[piste.groupKey] else { continue }
            for p in piste.line {
                let d = GeoMath.distance(point, p)
                if d < (best?.1 ?? .infinity) { best = (item, d) }
            }
        }
        return best.map { (item: $0.0, distance: $0.1) }
    }

    /// Pisten, die an einem Tag zum ersten Mal gefahren wurden (für „+4 neue Pisten“).
    static func newKeys(on dayKeys: Set<String>, before earlier: Set<String>) -> Set<String> {
        dayKeys.subtracting(earlier)
    }
}
