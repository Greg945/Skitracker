import Foundation

/// Welche Pisten an der Bergstation eines Lifts losgehen, auch über einen kurzen Skiweg oder das erste Stück einer anderen Piste.
nonisolated struct LiftExits: Sendable {
    struct Exit: Identifiable, Hashable, Sendable {
        var id: String { key }
        /// `Piste.groupKey`
        var key: String
        var ref: String
        var difficulty: PisteDifficulty
        /// Weg von der Bergstation bis zum Einstieg, m.
        var distance: Double
    }

    struct Tuning: Sendable {
        /// Pisten rund um die Bergstation, m.
        var stationRadius = 120.0
        /// Pisten, die höher beginnen, erreicht man nur zu Fuß, m.
        var maxClimb = 5.0
        /// So weit fährt man höchstens bis zur Abzweigung, m.
        var maxDistance = 350.0
        /// So viel der Piste muss ab dort noch vor einem liegen, m. Sonst endet sie nur an der Station.
        var minRemaining = 250.0

        static let standard = Tuning()
    }

    /// Je Lift (`groupKey`), die nächsten zuerst.
    private let exits: [String: [Exit]]

    subscript(lift key: String) -> [Exit] { exits[key] ?? [] }

    /// Lifte (`groupKey`), von deren Bergstation man auf diese Piste kommt, die nächsten zuerst.
    func lifts(toPiste key: String) -> [String] {
        exits.compactMap { lift, list in list.first { $0.key == key }.map { (lift: lift, distance: $0.distance) } }
            .sorted { ($0.distance, $0.lift) < ($1.distance, $1.lift) }.map(\.lift)
    }

    init(resort: Resort, network net: SkiNetwork, tuning: Tuning = .standard) {
        let numbered = PisteCollection.numberedPistes(of: resort)
        var remaining: [String: [Int: Double]] = [:]
        var out: [String: [Exit]] = [:]
        for (key, tops) in net.liftTops {
            // Bei zwei Sektionen zählt die oberste Station.
            guard let top = tops.max(by: { (net.nodes[$0].elevation ?? 0) < (net.nodes[$1].elevation ?? 0) }) else { continue }
            var found: [String: Double] = [:]
            for (node, distance) in net.distances(from: net.nodes[top], radius: tuning.stationRadius, maxClimb: tuning.maxClimb, limit: tuning.maxDistance) {
                for case .piste(let piste, _) in net.edges[node].map(\.kind) where numbered[piste] != nil && distance < found[piste] ?? .infinity {
                    if remaining[piste] == nil { remaining[piste] = net.remainingLengths(along: piste) }
                    if remaining[piste]?[node] ?? 0 >= tuning.minRemaining { found[piste] = distance }
                }
            }
            out[key] = found.compactMap { piste, distance in
                numbered[piste].map { Exit(key: piste, ref: $0.ref ?? "", difficulty: $0.difficulty, distance: distance) }
            }
            .sorted { ($0.distance, $0.ref) < ($1.distance, $1.ref) }
        }
        exits = out
    }
}

nonisolated extension SkiNetwork {
    /// Strecke ab einer Station zu allen Knoten bis `limit`, nur über Pisten und Übergänge, ohne Lift.
    func distances(from station: Node, radius: Double, maxClimb: Double, limit: Double) -> [Int: Double] {
        var best: [Int: Double] = [:]
        for j in near(station.point, radius: radius) {
            if let a = station.elevation, let b = nodes[j].elevation, b > a + maxClimb { continue }
            best[j] = GeoMath.distance(station.point, nodes[j].point)
        }
        var open = Set(best.keys)
        while let node = open.min(by: { best[$0]! < best[$1]! }) {
            open.remove(node)
            for e in edges[node] {
                if case .lift = e.kind { continue }
                let d = best[node]! + e.distance
                if d <= limit, d < best[e.to] ?? .infinity { best[e.to] = d; open.insert(e.to) }
            }
        }
        return best
    }

    /// Wie weit es auf dieser Piste von jedem ihrer Knoten noch bergab geht, m (über alle anschließenden Wege).
    func remainingLengths(along key: String) -> [Int: Double] {
        var out: [Int: Double] = [:]
        var visiting: Set<Int> = []
        func isOn(_ node: Int) -> Bool { edges[node].contains { if case .piste(key, _) = $0.kind { true } else { false } } }
        func length(_ node: Int) -> Double {
            if let known = out[node] { return known }
            guard visiting.insert(node).inserted else { return 0 }
            defer { visiting.remove(node) }
            var best = 0.0
            for e in edges[node] {
                switch e.kind {
                case .piste(key, _): best = max(best, e.distance + length(e.to))
                case .walk where !isOn(node) && isOn(e.to): best = max(best, length(e.to))   // Ende eines Wegs, der nächste schließt an
                default: break
                }
            }
            out[node] = best
            return best
        }
        for node in nodes.indices where isOn(node) { _ = length(node) }
        return out
    }
}
