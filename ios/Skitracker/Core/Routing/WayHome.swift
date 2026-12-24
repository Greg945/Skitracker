import Foundation

/// Bis wann man spätestens losmuss, damit man mit den letzten Liften noch ins Tal kommt.
///
/// Rückwärts durchs Netz: Von jeder Stelle die späteste Abfahrtszeit, mit der das Tal noch erreichbar ist.
/// Ein Lift lässt einen nur bis zu seinem Betriebsschluss einsteigen; Gondeln und Pendelbahnen fahren auch
/// hinunter. Mit Reserve fürs Anstehen, weil ein verpasster letzter Lift eine lange Taxifahrt heißt.
nonisolated struct WayHome: Sendable {
    /// Wo man am Abend hinmuss.
    enum Base: String, CaseIterable, Codable, Sendable, Identifiable {
        case ischgl, samnaun
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ischgl: "Ischgl"
            case .samnaun: "Samnaun"
            }
        }
        /// Talstationen im Ort.
        var liftKeys: [String] {
            switch self {
            case .ischgl: ["lift:A1", "lift:A2", "lift:A3"]
            case .samnaun: ["lift:L1", "lift:L2"]
            }
        }
    }

    struct Tuning: Sendable {
        /// Reserve je Lift (Anstehen, letzter Wagen), s.
        var liftBuffer: TimeInterval = 10 * 60
        /// Allgemeine Reserve auf die Fahrzeit (Pausen, Stürze, Suchen).
        var timeFactor = 1.3
        /// Danach werden die Pisten präpariert, Minuten ab Mitternacht.
        var pistesClose = 17 * 60
        /// Standort muss so nah am Netz sein, m.
        var startRadius = 300.0
    }

    struct Answer: Hashable, Sendable {
        /// Späteste Abfahrt, Sekunden ab Mitternacht (Ortszeit).
        var latest: TimeInterval
        /// Der Lift, der zuerst knapp wird; nil = es geht ohne Lift ins Tal.
        var criticalLift: String?
    }

    let base: Base
    /// Späteste Abfahrt je Knoten (s ab Mitternacht), −∞ = kein Weg.
    private let latest: [Double]
    private let critical: [String?]
    private let network: SkiNetwork
    private let tuning: Tuning

    /// `closing`: Betriebsschluss je `Lift.groupKey` in Minuten ab Mitternacht (0 = heute zu).
    init(network: SkiNetwork, resort: Resort, base: Base, closing: [String: Int], closedPistes: Set<String> = [],
         ability: SkiNetwork.Ability, tuning: Tuning = Tuning()) {
        self.base = base
        self.network = network
        self.tuning = tuning
        var latest = [Double](repeating: -.infinity, count: network.nodes.count)
        var critical = [String?](repeating: nil, count: network.nodes.count)

        // Kanten umdrehen: (von, Fahrzeit, Lift)
        struct Reverse { var from: Int; var time: Double; var lift: String? }
        var incoming = [[Reverse]](repeating: [], count: network.nodes.count)
        for (from, edges) in network.edges.enumerated() {
            for e in edges {
                switch e.kind {
                case .piste(let key, let difficulty):
                    guard ability.allows(difficulty), !closedPistes.contains(key) else { continue }
                    incoming[e.to].append(Reverse(from: from, time: e.time * tuning.timeFactor))
                case .walk:
                    incoming[e.to].append(Reverse(from: from, time: e.time * tuning.timeFactor))
                case .lift(let key):
                    incoming[e.to].append(Reverse(from: from, time: e.time, lift: key))
                    if Self.runsDown(key, resort) { incoming[from].append(Reverse(from: e.to, time: e.time, lift: key)) }
                }
            }
        }

        var heap = MaxHeap()
        let end = Double(tuning.pistesClose) * 60
        for node in base.liftKeys.flatMap({ network.liftBottoms[$0] ?? [] }) where Self.isValley(node, base, network, resort) {
            latest[node] = end
            heap.push(end, node)
        }
        while let (time, node) = heap.pop() {
            guard time >= latest[node] else { continue }
            for r in incoming[node] {
                var departure = time - r.time
                var limit = critical[node]
                if let key = r.lift {
                    // Ohne bekannte Zeiten nicht darauf verlassen.
                    guard let close = closing[key], close > 0 else { continue }
                    let last = Double(close) * 60
                    if last < departure { departure = last; limit = key }
                    departure -= tuning.liftBuffer
                    if limit == nil { limit = key }
                }
                if departure > latest[r.from] {
                    latest[r.from] = departure
                    critical[r.from] = limit
                    heap.push(departure, r.from)
                }
            }
        }
        self.latest = latest
        self.critical = critical
    }

    /// Nur die Station im Ort zählt, nicht die Mittelstation (gleiche Liftnummer).
    private static func isValley(_ node: Int, _ base: Base, _ network: SkiNetwork, _ resort: Resort) -> Bool {
        let all = base.liftKeys.flatMap { network.liftBottoms[$0] ?? [] }.compactMap { network.nodes[$0].elevation }
        guard let lowest = all.min(), let own = network.nodes[node].elevation else { return true }
        return own < lowest + 150
    }

    private static func runsDown(_ key: String, _ resort: Resort) -> Bool {
        guard let kind = resort.lift(forGroup: key)?.kind else { return false }
        return kind == .gondola || kind == .cableCar
    }

    /// Späteste Abfahrt von hier. nil: nicht im Netz (`isOnNetwork`) oder kein Weg (mehr).
    func latestDeparture(from p: GeoPoint) -> Answer? {
        var best: Answer?
        for i in network.near(p, radius: tuning.startRadius) where latest[i].isFinite {
            let t = latest[i] - GeoMath.distance(p, network.nodes[i].point) / network.tuning.walkSpeed * 0.5
            if t > best?.latest ?? -.infinity { best = Answer(latest: t, criticalLift: critical[i]) }
        }
        return best
    }

    /// Späteste Abfahrt an einem Knoten des Netzes, −∞ = kein Weg.
    func latestDeparture(node: Int) -> Double { latest[node] }

    /// Ob hier überhaupt Pisten oder Stationen sind. Mitten auf einer Liftfahrt oder im Gelände nicht; dann lässt sich
    /// nichts sagen, auch nicht „kein Weg mehr“.
    func isOnNetwork(_ p: GeoPoint) -> Bool { !network.near(p, radius: tuning.startRadius).isEmpty }

    /// Talstationen im Ort (je Lift die unterste).
    static func valleyStations(_ base: Base, _ resort: Resort) -> [GeoPoint] {
        base.liftKeys.compactMap { key in
            resort.lifts.filter { $0.groupKey == key }.min { ($0.bottomElevation ?? .infinity) < ($1.bottomElevation ?? .infinity) }?.line.first
        }
    }

    private struct MaxHeap {
        private var items: [(Double, Int)] = []
        mutating func push(_ v: Double, _ n: Int) {
            items.append((v, n))
            var i = items.count - 1
            while i > 0, items[(i - 1) / 2].0 < items[i].0 { items.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
        }
        mutating func pop() -> (Double, Int)? {
            guard let top = items.first else { return nil }
            let last = items.removeLast()
            guard !items.isEmpty else { return top }
            items[0] = last
            var i = 0
            while true {
                var m = i
                for c in [2 * i + 1, 2 * i + 2] where c < items.count && items[c].0 > items[m].0 { m = c }
                if m == i { return top }
                items.swapAt(i, m); i = m
            }
        }
    }
}
