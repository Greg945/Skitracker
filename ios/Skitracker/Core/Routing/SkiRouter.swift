import Foundation

/// Navigation im Skigebiet: Pisten und Lifte als gerichteter Graph, kürzeste Fahrzeit per Dijkstra.
/// Pisten werden nur bergab befahren (Richtung aus den Höhen im Paket), Lifte nur von der Tal- zur
/// Bergstation. Zwischen nahen Pisten und an Lift-Stationen gibt es kurze Übergänge (Schieben/Gehen).
/// Wartezeiten zählen bewusst nicht (Gregs Entscheidung vom 20.12.2026), nur Fahrzeit laut Plan.
nonisolated struct SkiNetwork: Sendable {
    /// Welche Pisten erlaubt sind.
    enum Ability: String, CaseIterable, Sendable, Codable {
        /// nur blaue (und Skiwege)
        case easy
        /// blaue und rote
        case intermediate
        /// alle
        case expert

        func allows(_ d: PisteDifficulty) -> Bool {
            switch d {
            case .novice, .easy, .unknown: true
            case .intermediate: self != .easy
            case .advanced, .expert, .freeride, .extreme: self == .expert
            }
        }
    }

    enum EdgeKind: Hashable, Sendable {
        case piste(key: String, difficulty: PisteDifficulty)
        case lift(key: String)
        case walk
    }

    struct Node: Sendable {
        var point: GeoPoint
        var elevation: Double?
    }

    struct Edge: Sendable {
        var to: Int
        var kind: EdgeKind
        var distance: Double
        /// Fahrzeit in s.
        var time: Double
    }

    struct Tuning: Sendable {
        /// Abstand der Stützpunkte entlang einer Piste, m.
        var step = 20.0
        /// Übergang zwischen zwei Pisten bis zu diesem Abstand, m.
        var linkRadius = 25.0
        /// Übergang Piste ↔ Lift-Station, m.
        var stationRadius = 60.0
        /// Übergänge dürfen höchstens so viel bergauf gehen, m.
        var maxClimb = 3.0
        /// Tempo auf der Piste (wie `ElementFacts.estimatedRunTime`), m/s.
        var runSpeed = 25 / 3.6
        /// Gehen/Schieben, m/s.
        var walkSpeed = 1.2
        /// Fester Aufschlag je Übergang (Abschnallen, Orientieren), s.
        var transferPenalty = 20.0
        /// Liftfahrt ohne Plan-Fahrzeit, m/s.
        var liftSpeed = 5.0
        /// Einstieg ins Netz vom eigenen Standort, m.
        var startRadius = 200.0
    }

    private(set) var nodes: [Node] = []
    private(set) var edges: [[Edge]] = []
    let tuning: Tuning
    private var grid: [GridKey: [Int]] = [:]
    /// Knoten der Tal- bzw. Bergstation je Lift-Gruppe.
    private(set) var liftBottoms: [String: [Int]] = [:]
    private(set) var liftTops: [String: [Int]] = [:]
    /// Oberster Knoten je Pisten-Gruppe (Start der Piste).
    private(set) var pisteTops: [String: [Int]] = [:]
    private let projection: LocalProjection

    private struct GridKey: Hashable { var x: Int; var y: Int }

    init(resort: Resort, tuning: Tuning = Tuning()) {
        self.tuning = tuning
        let c = resort.manifest.center
        projection = LocalProjection(origin: GeoPoint(latitude: c.count > 1 ? c[1] : 47, longitude: c.first ?? 10))

        var pisteNodes: [Int] = []
        for piste in resort.pistes where !piste.isArea && piste.line.count >= 2 {
            var line = piste.line
            var ele = piste.elevations
            if let e = ele, e.count == line.count, let first = e.first, let last = e.last, first < last {
                line.reverse(); ele = e.reversed()
            }
            let dense = Self.densify(line, elevations: ele, step: tuning.step)
            var prev: Int?
            for (p, e) in dense {
                let idx = addNode(Node(point: p, elevation: e))
                pisteNodes.append(idx)
                if let prev {
                    let d = GeoMath.distance(nodes[prev].point, p)
                    edges[prev].append(Edge(to: idx, kind: .piste(key: piste.groupKey, difficulty: piste.difficulty),
                                            distance: d, time: d / tuning.runSpeed))
                } else if !piste.isConnection {
                    pisteTops[piste.groupKey, default: []].append(idx)
                }
                prev = idx
            }
        }
        // Übergänge zwischen Pisten
        for idx in pisteNodes {
            let n = nodes[idx]
            for j in near(n.point, radius: tuning.linkRadius) where j != idx {
                guard !edges[idx].contains(where: { $0.to == j }) else { continue }
                if let a = n.elevation, let b = nodes[j].elevation, b > a + tuning.maxClimb { continue }
                let d = GeoMath.distance(n.point, nodes[j].point)
                edges[idx].append(Edge(to: j, kind: .walk, distance: d, time: d / tuning.walkSpeed + 2))
            }
        }
        // Lifte: Tal → Berg, Stationen mit nahen Pistenknoten verbinden
        for lift in resort.lifts where lift.line.count >= 2 {
            let bottom = addNode(Node(point: lift.line[0], elevation: lift.bottomElevation))
            let top = addNode(Node(point: lift.line[lift.line.count - 1], elevation: lift.topElevation))
            let length = lift.length > 0 ? lift.length : GeoMath.length(of: lift.line)
            edges[bottom].append(Edge(to: top, kind: .lift(key: lift.groupKey), distance: length,
                                      time: lift.duration ?? length / tuning.liftSpeed))
            liftBottoms[lift.groupKey, default: []].append(bottom)
            liftTops[lift.groupKey, default: []].append(top)
            for j in near(lift.line[0], radius: tuning.stationRadius) where j != bottom && j != top {
                let d = GeoMath.distance(nodes[j].point, lift.line[0])
                edges[j].append(Edge(to: bottom, kind: .walk, distance: d, time: d / tuning.walkSpeed + tuning.transferPenalty))
            }
            for j in near(lift.line[lift.line.count - 1], radius: tuning.stationRadius) where j != bottom && j != top {
                let d = GeoMath.distance(nodes[j].point, lift.line[lift.line.count - 1])
                edges[top].append(Edge(to: j, kind: .walk, distance: d, time: d / tuning.walkSpeed + tuning.transferPenalty))
            }
        }
        // Sektionen einer Bahn (Bergstation I = Talstation II) und Umstiege zwischen Liften an derselben Station
        for (_, tops) in liftTops {
            for t in tops {
                for j in near(nodes[t].point, radius: tuning.stationRadius) where j != t {
                    guard liftBottoms.values.contains(where: { $0.contains(j) }) else { continue }
                    let d = GeoMath.distance(nodes[t].point, nodes[j].point)
                    edges[t].append(Edge(to: j, kind: .walk, distance: d, time: d / tuning.walkSpeed + tuning.transferPenalty))
                }
            }
        }
    }

    // MARK: Aufbau

    private mutating func addNode(_ n: Node) -> Int {
        nodes.append(n)
        edges.append([])
        let idx = nodes.count - 1
        grid[cell(n.point), default: []].append(idx)
        return idx
    }

    private func cell(_ p: GeoPoint) -> GridKey {
        let (e, n) = projection.project(p)
        return GridKey(x: Int((e / 50).rounded(.down)), y: Int((n / 50).rounded(.down)))
    }

    /// Knoten im Umkreis (m).
    func near(_ p: GeoPoint, radius: Double) -> [Int] {
        let c = cell(p), r = Int((radius / 50).rounded(.up))
        var out: [Int] = []
        for dx in -r...r {
            for dy in -r...r {
                for j in grid[GridKey(x: c.x + dx, y: c.y + dy)] ?? [] where GeoMath.distance(p, nodes[j].point) <= radius {
                    out.append(j)
                }
            }
        }
        return out
    }

    static func densify(_ line: [GeoPoint], elevations: [Double]?, step: Double) -> [(GeoPoint, Double?)] {
        var out: [(GeoPoint, Double?)] = [(line[0], elevations?.first)]
        for i in 1..<line.count {
            let a = line[i - 1], b = line[i]
            let d = GeoMath.distance(a, b)
            let n = max(1, Int(d / step))
            for k in 1...n {
                let f = Double(k) / Double(n)
                let p = GeoPoint(latitude: a.latitude + (b.latitude - a.latitude) * f,
                                 longitude: a.longitude + (b.longitude - a.longitude) * f)
                var e: Double?
                if let el = elevations, el.count == line.count { e = el[i - 1] + (el[i] - el[i - 1]) * f }
                out.append((p, e))
            }
        }
        return out
    }

    // MARK: Ziele

    /// Zielknoten für eine Piste (ihr oberster Punkt) oder einen Lift (Talstation).
    func goalNodes(forGroup key: String) -> [Int] {
        if key.hasPrefix("lift:") { return liftBottoms[key] ?? [] }
        return pisteTops[key] ?? []
    }

    // MARK: Suche

    /// Einstieg ins Netz: Knoten um den Standort mit der Zeit dorthin.
    func starts(near p: GeoPoint) -> [(node: Int, time: Double)] {
        near(p, radius: tuning.startRadius).map { ($0, GeoMath.distance(p, nodes[$0].point) / tuning.walkSpeed * 0.5) }
    }

    /// Fahrzeiten ab einem Start zu allen Knoten (Dijkstra).
    struct Search: Sendable {
        fileprivate var best: [Double]
        fileprivate var prev: [Int]
        fileprivate var prevEdge: [Edge?]
        fileprivate(set) var reached: Int?
        /// Knoten mit der längsten Fahrzeit.
        fileprivate(set) var farthest: Int?

        func cost(to node: Int) -> Double { best[node] }

        /// Weg zum Knoten, leer am Start selbst.
        func hops(to goal: Int, in net: SkiNetwork) -> [Hop] {
            var hops: [Hop] = []
            var node = goal
            while prev[node] >= 0, let e = prevEdge[node] {
                hops.append(Hop(from: net.nodes[prev[node]].point, to: net.nodes[node].point, kind: e.kind, distance: e.distance, time: e.time))
                node = prev[node]
            }
            return hops.reversed()
        }
    }

    /// `goals`: Suche endet beim ersten erreichten; leer = überallhin.
    func search(from starts: [(node: Int, time: Double)], to goals: Set<Int> = [], ability: Ability, avoiding closed: Set<String> = []) -> Search {
        search(from: starts, to: goals) { e in
            switch e.kind {
            case .piste(let key, let d): ability.allows(d) && !closed.contains(key)
            case .lift(let key): !closed.contains(key)
            case .walk: true
            }
        }
    }

    /// Nur auf dieser Piste, mit Übergängen zwischen ihren Teilstücken.
    func search(from starts: [(node: Int, time: Double)], along key: String, ability: Ability = .expert) -> Search {
        func isOn(_ node: Int) -> Bool { edges[node].contains { if case .piste(key, _) = $0.kind { true } else { false } } }
        return search(from: starts, to: []) { e in
            switch e.kind {
            case .piste(let k, let d): k == key && ability.allows(d)
            case .lift: false
            case .walk: isOn(e.to)
            }
        }
    }

    private func search(from starts: [(node: Int, time: Double)], to goals: Set<Int>, allows: (Edge) -> Bool) -> Search {
        var s = Search(best: [Double](repeating: .infinity, count: nodes.count), prev: [Int](repeating: -1, count: nodes.count),
                       prevEdge: [Edge?](repeating: nil, count: nodes.count))
        var heap = MinHeap()
        for (j, t) in starts where t < s.best[j] { s.best[j] = t; heap.push(t, j) }
        while let (cost, node) = heap.pop() {
            guard cost <= s.best[node] else { continue }
            s.farthest = node
            if goals.contains(node) { s.reached = node; break }
            for e in edges[node] where allows(e) {
                let c = cost + e.time
                if c < s.best[e.to] {
                    s.best[e.to] = c; s.prev[e.to] = node; s.prevEdge[e.to] = e
                    heap.push(c, e.to)
                }
            }
        }
        return s
    }

    /// Schnellster Weg vom Standort zu einem der Zielknoten. nil, wenn kein Weg existiert.
    /// `avoiding`: heute geschlossene Lifte und Pisten (`groupKey`).
    func route(from start: GeoPoint, to goals: [Int], ability: Ability, avoiding closed: Set<String> = []) -> [Hop]? {
        guard !goals.isEmpty else { return nil }
        let found = search(from: starts(near: start), to: Set(goals), ability: ability, avoiding: closed)
        guard let goal = found.reached else { return nil }
        let hops = found.hops(to: goal, in: self)
        if hops.isEmpty { return [Hop(from: start, to: nodes[goal].point, kind: .walk, distance: GeoMath.distance(start, nodes[goal].point), time: 0)] }
        return hops
    }

    struct Hop: Sendable {
        var from: GeoPoint
        var to: GeoPoint
        var kind: EdgeKind
        var distance: Double
        var time: Double
    }

    /// Kleiner Binär-Heap für Dijkstra.
    private struct MinHeap {
        private var items: [(Double, Int)] = []
        mutating func push(_ cost: Double, _ node: Int) {
            items.append((cost, node))
            var i = items.count - 1
            while i > 0 {
                let p = (i - 1) / 2
                guard items[i].0 < items[p].0 else { break }
                items.swapAt(i, p); i = p
            }
        }
        mutating func pop() -> (Double, Int)? {
            guard !items.isEmpty else { return nil }
            let top = items[0]
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var i = 0
                while true {
                    let l = 2 * i + 1, r = l + 1
                    var m = i
                    if l < items.count, items[l].0 < items[m].0 { m = l }
                    if r < items.count, items[r].0 < items[m].0 { m = r }
                    if m == i { break }
                    items.swapAt(i, m); i = m
                }
            }
            return top
        }
    }
}

/// Eine fertig geplante Route: Schritte („links auf Piste 14“, „Lift Pardatschgrat“) und die Linie.
nonisolated struct SkiRoute: Sendable, Equatable {
    enum Turn: String, Sendable { case left, right, straight }

    struct Step: Sendable, Equatable, Identifiable {
        enum Kind: Sendable, Equatable { case piste(difficulty: PisteDifficulty), lift, walk }
        var index: Int
        var kind: Kind
        /// `groupKey` der Piste bzw. des Lifts; nil beim Gehen.
        var key: String?
        var title: String
        var distance: Double
        var time: Double
        /// Richtung beim Einbiegen.
        var turn: Turn
        /// Linie dieses Schritts.
        var line: [GeoPoint]
        /// Strecke vom Routenanfang bis zum Beginn dieses Schritts, m.
        var offset: Double
        var id: Int { index }
    }

    var steps: [Step]
    var line: [GeoPoint]
    /// Strecke ab Start je Punkt von `line`, m.
    var cumulative: [Double]
    var goalTitle: String

    var distance: Double { cumulative.last ?? 0 }
    var time: Double { steps.reduce(0) { $0 + $1.time } }
    var liftCount: Int { steps.filter { $0.kind == .lift }.count }

    static func == (a: SkiRoute, b: SkiRoute) -> Bool { a.line == b.line && a.goalTitle == b.goalTitle }

    /// Hops zu Schritten zusammenfassen: gleiche Piste/gleicher Lift hintereinander = ein Schritt,
    /// kurze Übergänge (Gehen < 80 m) werden dem nächsten Schritt zugeschlagen.
    init(hops: [SkiNetwork.Hop], resort: Resort, goalTitle: String) {
        self.goalTitle = goalTitle
        var steps: [Step] = []
        var line: [GeoPoint] = []
        var cumulative: [Double] = []
        func append(_ p: GeoPoint) {
            if let last = line.last {
                let d = GeoMath.distance(last, p)
                guard d > 0.01 else { return }
                cumulative.append((cumulative.last ?? 0) + d)
            } else {
                cumulative.append(0)
            }
            line.append(p)
        }
        for hop in hops {
            let key: String?, kind: Step.Kind, title: String
            switch hop.kind {
            case .piste(let k, let d):
                key = k; kind = .piste(difficulty: d); title = resort.title(forGroup: k)
            case .lift(let k):
                key = k; kind = .lift; title = resort.title(forGroup: k)
            case .walk:
                key = nil; kind = .walk; title = String(localized: "Zu Fuß / schieben")
            }
            if line.isEmpty { append(hop.from) }
            let offsetBefore = cumulative.last ?? 0
            append(hop.to)
            if var last = steps.last, last.key == key, last.kind == kind {
                last.distance += hop.distance; last.time += hop.time; last.line.append(hop.to)
                steps[steps.count - 1] = last
            } else {
                steps.append(Step(index: steps.count, kind: kind, key: key, title: title, distance: hop.distance,
                                  time: hop.time, turn: .straight, line: [hop.from, hop.to], offset: offsetBefore))
            }
        }
        // Kurze Geh-Stücke und kurze namenlose Verbindungen weglassen (sie sind Teil des Übergangs),
        // ihre Strecke und Zeit gehen in den Schritt davor.
        func minor(_ s: Step) -> Bool {
            switch s.kind {
            case .walk: s.distance < 80
            case .piste: s.distance < 250 && (s.key.flatMap { resort.piste(forGroup: $0)?.ref }?.isEmpty ?? true)
            case .lift: false
            }
        }
        if steps.contains(where: { !minor($0) }) {
            var kept: [Step] = []
            for s in steps {
                if minor(s), var last = kept.last {
                    last.distance += s.distance; last.time += s.time; last.line += s.line
                    kept[kept.count - 1] = last
                } else if minor(s) {
                    continue
                } else {
                    kept.append(s)
                }
            }
            steps = kept
        }
        // Gleiche Piste nach einem weggelassenen Übergang wieder zusammenfügen
        var merged: [Step] = []
        for s in steps {
            if var last = merged.last, last.key != nil, last.key == s.key {
                last.distance += s.distance; last.time += s.time; last.line += s.line
                merged[merged.count - 1] = last
            } else {
                merged.append(s)
            }
        }
        // Richtung beim Einbiegen aus dem Kurs davor und danach
        for i in merged.indices {
            merged[i].index = i
            guard i > 0 else { continue }
            let before = merged[i - 1].line, after = merged[i].line
            guard before.count >= 2, after.count >= 2 else { continue }
            let inBearing = GeoMath.bearing(from: before[max(0, before.count - 3)], to: before[before.count - 1])
            let outBearing = GeoMath.bearing(from: after[0], to: after[min(after.count - 1, 2)])
            let delta = (outBearing - inBearing + 540).truncatingRemainder(dividingBy: 360) - 180
            merged[i].turn = abs(delta) < 30 ? .straight : (delta < 0 ? .left : .right)
        }
        self.steps = merged
        self.line = line
        self.cumulative = cumulative
    }

    // MARK: Unterwegs

    /// Wo auf der Route man gerade ist.
    struct Progress: Sendable, Equatable {
        /// Strecke ab Start bis zur nächstgelegenen Stelle der Route, m.
        var along: Double
        /// Abstand zur Route, m.
        var offRoute: Double
        /// Aktueller Schritt.
        var stepIndex: Int
        /// Strecke bis zum Beginn des nächsten Schritts (nil im letzten Schritt), m.
        var toNext: Double?
        /// Strecke bis zum Ziel, m.
        var remaining: Double
        var arrived: Bool
    }

    /// So weit voraus wird zuerst gesucht, m: Fährt eine Route zweimal denselben Lift, gilt der nächste, nicht der spätere.
    private static let lookAhead = 1500.0

    /// Fortschritt für einen Standort. `hint` = bisherige Strecke, damit die Suche nicht zurückspringt.
    /// Gemessen wird zu den Strecken zwischen den Punkten: Ein Lift hat nur Anfang und Ende.
    func progress(at p: GeoPoint, hint: Double = 0) -> Progress {
        let projection = LocalProjection(origin: p)
        let xy = line.map { projection.project($0) }
        var near = (along: 0.0, distance: Double.infinity), any = near
        for i in line.indices {
            let from = max(i - 1, 0)
            let a = xy[from], b = xy[i]
            let dx = b.east - a.east, dy = b.north - a.north, length2 = dx * dx + dy * dy
            let t = length2 > 0 ? max(0, min(1, -(a.east * dx + a.north * dy) / length2)) : 0
            let along = cumulative[from] + (cumulative[i] - cumulative[from]) * t
            guard along >= hint - 150 else { continue }
            let d = hypot(a.east + t * dx, a.north + t * dy)
            if d < any.distance { any = (along, d) }
            if along <= hint + Self.lookAhead, d < near.distance { near = (along, d) }
        }
        let best = near.distance <= any.distance + 15 ? near : any
        let along = best.along, bestD = best.distance
        let stepIndex = steps.lastIndex { $0.offset <= along + 1 } ?? 0
        let toNext = stepIndex + 1 < steps.count ? max(0, steps[stepIndex + 1].offset - along) : nil
        let remaining = max(0, distance - along)
        return Progress(along: along, offRoute: bestD, stepIndex: stepIndex, toNext: toNext, remaining: remaining,
                        arrived: remaining < 40)
    }
}
