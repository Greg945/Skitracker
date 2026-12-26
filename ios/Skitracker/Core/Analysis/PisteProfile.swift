import Foundation

/// Höhenprofil einer Piste von oben nach unten, aus den Pistenlinien und dem Geländemodell. Eigene Fahrten braucht es dafür nicht.
///
/// Eine Nummer besteht oft aus mehreren Wegen mit Varianten und Abzweigen. Gesucht wird darin die längste durchgehende Abfahrt; was
/// sie nicht berührt, wird zu weiteren Profilen.
nonisolated struct PisteProfile: Hashable, Sendable {
    struct Sample: Hashable, Sendable, Identifiable {
        var id: Double { distance }
        /// Strecke ab dem oberen Ende, m.
        var distance: Double
        var altitude: Double
        /// Gefälle an dieser Stelle in Prozent, bergauf negativ.
        var gradient: Double
        var coordinate: GeoPoint
    }

    /// Steilheit wie bei der Einstufung von Pisten üblich: blau bis 25 %, rot bis 40 %, darüber schwarz.
    enum Steepness: Int, CaseIterable, Sendable {
        case easy, medium, steep

        init(gradient: Double) { self = gradient <= 25 ? .easy : gradient <= 40 ? .medium : .steep }
    }

    struct Tuning: Sendable {
        /// Abstand der Stützstellen, m.
        var step = 20.0
        /// Glättung nach jeder Seite in Stützstellen: Das Geländemodell ist auf rund ± 1 m genau.
        var smoothing = 2
        /// So nah müssen zwei Wege beieinander liegen, damit man vom einen auf den anderen fährt, m.
        var joint = 60.0
        /// Ein Wechsel muss mindestens so viel Strecke bringen, sonst springt das Profil zwischen parallelen Spuren, m.
        var jointCost = 80.0
        /// Kürzere Reste bekommen kein eigenes Profil, m.
        var minLength = 250.0
        var maxProfiles = 4
        /// Länge für das steilste Stück, m.
        var steepestOver = 100.0
        /// Flacher als so viel Prozent braucht man Schwung.
        var flat = 6.0
        /// Kürzere Flachstücke stören nicht, m.
        var minFlat = 120.0
    }

    var samples: [Sample]
    /// Größtes mittleres Gefälle auf 100 m, Prozent.
    var steepest: Double
    /// Mitte des steilsten Stücks, m ab oben.
    var steepestAt: Double
    /// Längstes Flachstück, m ab oben; nil = keins.
    var flat: ClosedRange<Double>?

    var length: Double { samples.last?.distance ?? 0 }
    var top: Double { samples.first?.altitude ?? 0 }
    var bottom: Double { samples.last?.altitude ?? 0 }
    var gradient: Double { length > 0 ? (top - bottom) / length * 100 : 0 }

    func nearest(toDistance d: Double) -> Sample? { samples.min { abs($0.distance - d) < abs($1.distance - d) } }

    /// Anteil der Strecke je Steilheit.
    var shares: [Steepness: Double] {
        guard !samples.isEmpty else { return [:] }
        return Dictionary(grouping: samples) { Steepness(gradient: $0.gradient) }.mapValues { Double($0.count) / Double(samples.count) }
    }

    // MARK: Berechnen

    /// Das längste Profil zuerst. Leer, wenn die Piste keine Linie mit Höhen hat.
    static func all(for pistes: [Piste], terrain: (any ElevationModel)?, tuning: Tuning = Tuning()) -> [PisteProfile] {
        var nodes = nodes(of: pistes, tuning: tuning)
        var result: [PisteProfile] = []
        while result.count < tuning.maxProfiles, let path = longestDescent(nodes, tuning: tuning) {
            let points = path.map { nodes[$0] }
            guard length(points) >= (result.isEmpty ? tuning.step * 3 : tuning.minLength),
                  let profile = profile(along: points, terrain: terrain, tuning: tuning) else { break }
            result.append(profile)
            // Auch die Spuren direkt daneben sind damit gezeigt.
            for i in nodes.indices where !nodes[i].isUsed {
                nodes[i].isUsed = points.contains { GeoMath.distance($0.point, nodes[i].point) < tuning.joint }
            }
        }
        return result
    }

    /// Länge der längsten durchgehenden Abfahrt einer Piste, m. Ohne Höhen der längste einzelne Weg; nil ohne Linie.
    static func fullLength(of pistes: [Piste]) -> Double? {
        var tuning = Tuning()
        tuning.maxProfiles = 1
        return all(for: pistes, terrain: nil, tuning: tuning).first?.length
            ?? pistes.filter { !$0.isArea && $0.length > 0 }.map(\.length).max()
    }

    /// Profil entlang einer fertigen Linie, z. B. eines Schritts der Navigation. nil ohne Gelände oder unter 60 m.
    static func along(_ line: [GeoPoint], terrain: any ElevationModel, tuning: Tuning = Tuning()) -> PisteProfile? {
        let nodes = line.compactMap { p in
            terrain.elevation(latitude: p.latitude, longitude: p.longitude).map { Node(point: p, altitude: $0, way: 0, order: 0) }
        }
        guard nodes.count == line.count, nodes.count >= 2 else { return nil }
        return profile(along: nodes, terrain: terrain, tuning: tuning)
    }

    private struct Node {
        var point: GeoPoint
        var altitude: Double
        var way: Int
        /// Fällt entlang jedes Weges streng, auch wo die Piste kurz ansteigt. So kann kein Kreis entstehen.
        var order: Double
        var isUsed = false
    }

    private static func length(_ nodes: [Node]) -> Double {
        zip(nodes, nodes.dropFirst()).map { GeoMath.distance($0.point, $1.point) }.reduce(0, +)
    }

    /// Alle Wege bergab ausgerichtet und auf `step` verdichtet.
    private static func nodes(of pistes: [Piste], tuning: Tuning) -> [Node] {
        var nodes: [Node] = []
        for (way, p) in pistes.filter({ !$0.isArea }).enumerated() {
            guard var heights = p.elevations, heights.count == p.line.count, heights.count >= 2 else { continue }
            var line = p.line
            if heights[0] < heights[heights.count - 1] { line.reverse(); heights.reverse() }
            var order = Double.infinity
            func add(_ point: GeoPoint, _ altitude: Double) {
                order = min(order - 0.01, altitude)
                nodes.append(Node(point: point, altitude: altitude, way: way, order: order))
            }
            add(line[0], heights[0])
            for i in 1..<line.count {
                let a = line[i - 1], b = line[i], parts = max(1, Int((GeoMath.distance(a, b) / tuning.step).rounded(.up)))
                for k in 1...parts {
                    let f = Double(k) / Double(parts)
                    add(GeoPoint(latitude: a.latitude + (b.latitude - a.latitude) * f, longitude: a.longitude + (b.longitude - a.longitude) * f),
                        heights[i - 1] + (heights[i] - heights[i - 1]) * f)
                }
            }
        }
        return nodes
    }

    /// Längster Weg bergab durch die noch freien Stellen.
    private static func longestDescent(_ nodes: [Node], tuning: Tuning) -> [Int]? {
        let open = nodes.indices.filter { !nodes[$0].isUsed }.sorted { nodes[$0].order < nodes[$1].order }   // von unten nach oben
        var best = [Double](repeating: 0, count: nodes.count), next = [Int?](repeating: nil, count: nodes.count)
        for (position, i) in open.enumerated() {
            let n = nodes[i]
            if i + 1 < nodes.count, nodes[i + 1].way == n.way, !nodes[i + 1].isUsed {
                best[i] = GeoMath.distance(n.point, nodes[i + 1].point) + best[i + 1]
                next[i] = i + 1
            }
            for j in open[..<position] where nodes[j].way != n.way && best[j] - tuning.jointCost > best[i] && nodes[j].order < n.order {
                guard GeoMath.distance(n.point, nodes[j].point) <= tuning.joint else { continue }
                best[i] = best[j] - tuning.jointCost
                next[i] = j
            }
        }
        guard let start = open.max(by: { best[$0] < best[$1] }), best[start] > 0 else { return nil }
        var path = [start]
        while let n = next[path[path.count - 1]] { path.append(n) }
        return path
    }

    private static func profile(along nodes: [Node], terrain: (any ElevationModel)?, tuning: Tuning) -> PisteProfile? {
        // Gleichmäßige Stützstellen entlang des Weges
        var points: [(point: GeoPoint, altitude: Double)] = [(nodes[0].point, nodes[0].altitude)]
        var travelled = 0.0, due = tuning.step
        for (a, b) in zip(nodes, nodes.dropFirst()) {
            let d = GeoMath.distance(a.point, b.point)
            while d > 0, due <= travelled + d {
                let f = (due - travelled) / d
                points.append((GeoPoint(latitude: a.point.latitude + (b.point.latitude - a.point.latitude) * f,
                                        longitude: a.point.longitude + (b.point.longitude - a.point.longitude) * f),
                               a.altitude + (b.altitude - a.altitude) * f))
                due += tuning.step
            }
            travelled += d
        }
        guard points.count >= 3 else { return nil }
        let raw = points.map { terrain?.elevation(latitude: $0.point.latitude, longitude: $0.point.longitude) ?? $0.altitude }
        let count = raw.count
        let smooth = raw.indices.map { i in
            let r = min(tuning.smoothing, i, count - 1 - i)   // an den Enden schmaler, damit Start und Ziel stimmen
            return raw[(i - r)...(i + r)].reduce(0, +) / Double(2 * r + 1)
        }
        let samples = smooth.indices.map { i in
            let a = max(0, i - 1), b = min(count - 1, i + 1)
            return Sample(distance: Double(i) * tuning.step, altitude: smooth[i],
                          gradient: (smooth[a] - smooth[b]) / (Double(b - a) * tuning.step) * 100, coordinate: points[i].point)
        }
        let window = min(count - 1, max(1, Int((tuning.steepestOver / tuning.step).rounded())))
        let steepest = (0..<(count - window)).max { smooth[$0] - smooth[$0 + window] < smooth[$1] - smooth[$1 + window] } ?? 0
        return PisteProfile(samples: samples,
                            steepest: (smooth[steepest] - smooth[steepest + window]) / (Double(window) * tuning.step) * 100,
                            steepestAt: (Double(steepest) + Double(window) / 2) * tuning.step,
                            flat: longestFlat(samples, tuning: tuning))
    }

    /// Das Ende zählt nicht: Vor der Talstation läuft jede Piste flach aus.
    private static func longestFlat(_ samples: [Sample], tuning: Tuning) -> ClosedRange<Double>? {
        var best: ClosedRange<Double>?, start: Double?
        for s in samples {
            if s.gradient < tuning.flat { start = start ?? s.distance; continue }
            if let from = start, s.distance - from >= tuning.minFlat, s.distance - from > (best.map { $0.upperBound - $0.lowerBound } ?? 0) {
                best = from...s.distance
            }
            start = nil
        }
        return best
    }
}
