import Foundation

/// Selbst gewählter Start einer Route. Ohne ihn gilt der eigene Standort.
nonisolated struct NavigationOrigin: Hashable, Sendable {
    var point: GeoPoint
    var title: String
}

nonisolated extension SkiNetwork {
    /// Stelle im Netz, die einem Punkt auf der Karte am nächsten liegt.
    struct Entry: Hashable, Sendable {
        var point: GeoPoint
        /// Piste oder Lift an dieser Stelle (`groupKey`).
        var key: String?
    }

    /// So weit neben Piste und Lift darf man auf die Karte tippen, m.
    static let entryRadius = 500.0

    /// Nächste Piste oder Station zu einem frei gewählten Punkt; nil, wenn dort nichts ist.
    func entry(near p: GeoPoint, within limit: Double = entryRadius) -> Entry? {
        for radius in [60, 200, limit] where radius <= limit {
            let found = near(p, radius: radius).map { (node: $0, distance: GeoMath.distance(p, nodes[$0].point)) }
                .sorted { $0.distance < $1.distance }
            guard let first = found.first else { continue }
            // Der letzte Punkt einer Piste hat selbst keine Abfahrt mehr: Der Name kommt dann vom Nachbarn.
            let key = found.prefix { $0.distance <= first.distance + 40 }.lazy.compactMap { group(at: $0.node) }.first
            return Entry(point: nodes[first.node].point, key: key)
        }
        return nil
    }

    private func group(at node: Int) -> String? {
        for edge in edges[node] {
            switch edge.kind {
            case .piste(let key, _), .lift(let key): return key
            case .walk: continue
            }
        }
        return liftTops.first { $0.value.contains(node) }?.key
    }
}

nonisolated extension Resort {
    enum StationEnd: Hashable, Sendable { case bottom, top }

    /// Tal- bzw. Bergstation einer Bahn. Bei mehreren Sektionen die unterste bzw. oberste.
    func station(_ end: StationEnd, ofLift key: String) -> GeoPoint? {
        let sections = lifts.filter { $0.groupKey == key && $0.line.count >= 2 }
        return switch end {
        case .bottom: sections.min { ($0.bottomElevation ?? .infinity) < ($1.bottomElevation ?? .infinity) }?.line.first
        case .top: sections.max { ($0.topElevation ?? -.infinity) < ($1.topElevation ?? -.infinity) }?.line.last
        }
    }

    /// Oberster Punkt einer Piste, dort beginnt sie.
    func top(ofPiste key: String) -> GeoPoint? {
        let ways = pistes.filter { $0.groupKey == key && !$0.isArea && !$0.line.isEmpty }
        var best: (point: GeoPoint, elevation: Double)?
        for way in ways {
            guard let elevations = way.elevations, elevations.count == way.line.count else { continue }
            for (p, e) in zip(way.line, elevations) where e > best?.elevation ?? -.infinity { best = (p, e) }
        }
        return best?.point ?? ways.first?.line.first
    }
}
