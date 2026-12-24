import Foundation

/// Teil eines Abschnitts, der einer Piste bzw. einem Lift zugeordnet ist.
nonisolated struct ElementMatch: Codable, Hashable, Sendable {
    /// `Piste.groupKey` bzw. `Lift.groupKey`; `nil` = abseits jeder bekannten Piste.
    var key: String?
    /// Ein OSM-Weg der Gruppe (für Karte und Details).
    var elementID: String?
    var startIndex: Int
    var endIndex: Int
    /// Gefahrene Strecke in diesem Teil, m.
    var distance: Double
    /// Dauer in s und Höchstgeschwindigkeit in m/s dieses Teils (ab `DayAnalyzer.version` 3).
    var duration: Double?
    var maxSpeed: Double?

    /// Durchschnitt in m/s.
    var averageSpeed: Double? { duration.flatMap { $0 > 0 ? distance / $0 : nil } }
}

/// Ordnet Abfahrten Pisten und Liftfahrten Liften zu (PLAN 5.3).
///
/// Verfahren: Hidden-Markov-Modell mit Viterbi. Zustände sind die Pisten (bzw. Lifte) in der
/// Nähe jedes Punkts plus „abseits“. Nähe zur Linie macht einen Zustand wahrscheinlich,
/// Wechsel kosten etwas, so dass kurzes GPS-Zittern zwischen zwei Pisten keinen Wechsel ergibt.
/// Wege mit gleicher Pistennummer gelten als eine Piste.
nonisolated struct MapMatcher: Sendable {
    struct Tuning: Sendable {
        /// Suchradius um einen Punkt, m.
        var radius: Double = 45
        /// Streuung des GPS um die Linie, m.
        var sigma: Double = 15
        /// Kosten (log) für einen Pistenwechsel bzw. für ab-/auf die Piste.
        var switchCost: Double = 8
        var offCost: Double = 5
        /// Punkte nur alle so viele Meter auswerten.
        var sampleSpacing: Double = 10
        /// Kürzere Teile gehen im Nachbarn auf.
        var minPartDistance: Double = 120
    }

    struct Element: Sendable {
        var id: String
        var key: String
        var line: [GeoPoint]
    }

    let tuning: Tuning
    private let elements: [Element]
    private let index: SpatialIndex

    init(elements: [Element], tuning: Tuning = Tuning()) {
        self.elements = elements
        self.tuning = tuning
        index = SpatialIndex(lines: elements.map(\.line), cellSize: 100)
    }

    static func pistes(of resort: Resort) -> MapMatcher {
        MapMatcher(elements: resort.pistes.filter { !$0.isArea }.map { Element(id: $0.id, key: $0.groupKey, line: $0.line) })
    }

    /// Für „auf welcher Piste bin ich gerade“: kürzere Teile gelten schon, sonst käme eine Abzweigung über 100 m zu spät.
    static func livePistes(of resort: Resort) -> MapMatcher {
        MapMatcher(elements: resort.pistes.filter { !$0.isArea }.map { Element(id: $0.id, key: $0.groupKey, line: $0.line) },
                   tuning: Tuning(minPartDistance: 30))
    }

    /// Piste am letzten Punkt; nil abseits, im Lift und solange die Abfahrt erst beginnt. Nach der Abfahrt bleibt sie stehen, bis man
    /// die Piste verlässt oder in den Lift steigt. `segments`: Abschnitte dieser Punkte bis jetzt.
    func currentPiste(_ points: [TrackPoint], segments: [Segment]) -> String? {
        guard let i = segments.lastIndex(where: { $0.kind == .run }), !segments[i...].contains(where: { $0.kind == .lift || $0.kind == .queue }),
              let end = segments.last?.endIndex, end < points.count, end - segments[i].startIndex >= Self.minLivePoints else { return nil }
        return match(points, range: max(segments[i].startIndex, end - Self.livePoints)...end).last?.key
    }

    /// So viele Punkte zurück reichen für die Piste von jetzt (am Tag mit echten Pisten zu 94 % gleich wie die spätere Auswertung).
    static let livePoints = 60
    static let minLivePoints = 10

    static func lifts(of resort: Resort) -> MapMatcher {
        MapMatcher(elements: resort.lifts.map { Element(id: $0.id, key: $0.groupKey, line: $0.line) },
                   tuning: Tuning(radius: 60, sigma: 20, switchCost: 6, offCost: 4, sampleSpacing: 15, minPartDistance: 150))
    }

    /// Ordnet die Punkte `range` zu. Ergebnis deckt den ganzen Bereich lückenlos ab.
    func match(_ points: [TrackPoint], range: ClosedRange<Int>) -> [ElementMatch] {
        // 1. Stichproben: erster Punkt, dann alle `sampleSpacing` Meter.
        var samples: [Int] = [range.lowerBound]
        for i in range.dropFirst() where GeoMath.distance(points[samples.last!].coordinate, points[i].coordinate) >= tuning.sampleSpacing {
            samples.append(i)
        }

        // 2. Kandidaten je Stichprobe: nächste Entfernung zu jeder Gruppe in der Nähe.
        let candidates: [[(key: String, id: String, distance: Double)]] = samples.map { i in
            var best: [String: (String, Double)] = [:]
            for hit in index.query(points[i].coordinate, radius: tuning.radius) {
                let e = elements[hit.line]
                if hit.distance < (best[e.key]?.1 ?? .infinity) { best[e.key] = (e.id, hit.distance) }
            }
            return best.map { (key: $0.key, id: $0.value.0, distance: $0.value.1) }.sorted { $0.key < $1.key }
        }

        // 3. Viterbi. Zustand 0 = abseits, danach die Kandidaten.
        let offEmission = -(tuning.radius * tuning.radius) / (2 * tuning.sigma * tuning.sigma)
        func emission(_ d: Double) -> Double { -(d * d) / (2 * tuning.sigma * tuning.sigma) }
        var score: [Double] = [offEmission] + candidates[0].map { emission($0.distance) }
        var back: [[Int]] = [Array(repeating: 0, count: score.count)]
        for s in 1..<samples.count {
            let prevKeys: [String?] = [nil] + candidates[s - 1].map(\.key)
            let keys: [String?] = [nil] + candidates[s].map(\.key)
            var next = [Double](repeating: -.infinity, count: keys.count)
            var ptr = [Int](repeating: 0, count: keys.count)
            for (j, key) in keys.enumerated() {
                let e = j == 0 ? offEmission : emission(candidates[s][j - 1].distance)
                for (k, prev) in prevKeys.enumerated() {
                    let cost: Double = prev == key ? 0 : (prev == nil || key == nil ? tuning.offCost : tuning.switchCost)
                    let v = score[k] - cost + e
                    if v > next[j] { next[j] = v; ptr[j] = k }
                }
            }
            score = next
            back.append(ptr)
        }
        var state = score.indices.max { score[$0] < score[$1] } ?? 0
        var path = [Int](repeating: 0, count: samples.count)
        for s in stride(from: samples.count - 1, through: 0, by: -1) {
            path[s] = state
            state = back[s][state]
        }

        // 4. Teile bilden (Stichproben → Punktbereiche).
        var parts: [ElementMatch] = []
        for (s, st) in path.enumerated() {
            let key = st == 0 ? nil : candidates[s][st - 1].key
            let id = st == 0 ? nil : candidates[s][st - 1].id
            let start = samples[s]
            let end = s + 1 < samples.count ? samples[s + 1] - 1 : range.upperBound
            if let last = parts.last, last.key == key {
                parts[parts.count - 1].endIndex = end
            } else {
                parts.append(ElementMatch(key: key, elementID: id, startIndex: start, endIndex: end, distance: 0))
            }
        }
        parts = parts.map { withDistance($0, points) }

        // 5. Kurze Teile im längeren Nachbarn aufgehen lassen.
        while parts.count > 1, let i = parts.indices.filter({ parts[$0].distance < tuning.minPartDistance })
            .min(by: { parts[$0].distance < parts[$1].distance }) {
            let target: Int
            if i == 0 { target = 1 } else if i == parts.count - 1 { target = i - 1 } else {
                target = parts[i - 1].distance >= parts[i + 1].distance ? i - 1 : i + 1
            }
            let lo = min(i, target), hi = max(i, target)
            var merged = parts[target]
            merged.startIndex = parts[lo].startIndex
            merged.endIndex = parts[hi].endIndex
            parts.replaceSubrange(lo...hi, with: [withDistance(merged, points)])
            // Gleiche Nachbarn zusammenfassen
            var j = 1
            while j < parts.count {
                if parts[j].key == parts[j - 1].key {
                    parts[j - 1].endIndex = parts[j].endIndex
                    parts[j - 1] = withDistance(parts[j - 1], points)
                    parts.remove(at: j)
                } else { j += 1 }
            }
        }
        return parts
    }

    private func withDistance(_ m: ElementMatch, _ points: [TrackPoint]) -> ElementMatch {
        var m = m
        m.distance = m.startIndex < m.endIndex
            ? (m.startIndex..<m.endIndex).reduce(0) { $0 + GeoMath.distance(points[$1].coordinate, points[$1 + 1].coordinate) }
            : 0
        return m
    }
}

/// Raster-Index über Liniensegmente für schnelle Abstandssuche.
nonisolated struct SpatialIndex: Sendable {
    struct Hit { var line: Int; var distance: Double }
    private struct Seg { var line: Int; var a: (Double, Double); var b: (Double, Double) }

    private let projection: LocalProjection
    private let cellSize: Double
    private var cells: [Int64: [Int]] = [:]
    private var segments: [Seg] = []

    init(lines: [[GeoPoint]], cellSize: Double) {
        let origin = lines.first(where: { !$0.isEmpty })?.first ?? GeoPoint(latitude: 0, longitude: 0)
        projection = LocalProjection(origin: origin)
        self.cellSize = cellSize
        for (li, line) in lines.enumerated() {
            let pts = line.map { projection.project($0) }
            for (a, b) in zip(pts, pts.dropFirst()) {
                let idx = segments.count
                segments.append(Seg(line: li, a: (a.east, a.north), b: (b.east, b.north)))
                let x0 = Int(floor(min(a.east, b.east) / cellSize)), x1 = Int(floor(max(a.east, b.east) / cellSize))
                let y0 = Int(floor(min(a.north, b.north) / cellSize)), y1 = Int(floor(max(a.north, b.north) / cellSize))
                for x in x0...x1 { for y in y0...y1 { cells[Self.key(x, y), default: []].append(idx) } }
            }
        }
    }

    private static func key(_ x: Int, _ y: Int) -> Int64 { Int64(x) << 32 | Int64(UInt32(bitPattern: Int32(y))) }

    /// Alle Linien innerhalb `radius`, je Linie der kleinste Abstand.
    func query(_ p: GeoPoint, radius: Double) -> [Hit] {
        let q = projection.project(p)
        let x0 = Int(floor((q.east - radius) / cellSize)), x1 = Int(floor((q.east + radius) / cellSize))
        let y0 = Int(floor((q.north - radius) / cellSize)), y1 = Int(floor((q.north + radius) / cellSize))
        var best: [Int: Double] = [:]
        for x in x0...x1 {
            for y in y0...y1 {
                for idx in cells[Self.key(x, y)] ?? [] {
                    let s = segments[idx]
                    let d = Self.distance((q.east, q.north), s.a, s.b)
                    if d <= radius, d < (best[s.line] ?? .infinity) { best[s.line] = d }
                }
            }
        }
        return best.map { Hit(line: $0.key, distance: $0.value) }
    }

    private static func distance(_ p: (Double, Double), _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let dx = b.0 - a.0, dy = b.1 - a.1
        let len2 = dx * dx + dy * dy
        let t = len2 > 0 ? max(0, min(1, ((p.0 - a.0) * dx + (p.1 - a.1) * dy) / len2)) : 0
        let ex = a.0 + t * dx - p.0, ey = a.1 + t * dy - p.1
        return (ex * ex + ey * ey).squareRoot()
    }
}
