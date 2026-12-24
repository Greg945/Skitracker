import Foundation

/// Eine Runde über mehrere Pisten: immer als Nächstes die, die mit Hinweg und Abfahrt am schnellsten gefahren ist.
/// Nicht die beste aller Runden, aber eine gute, und in Millisekunden gerechnet.
nonisolated struct PisteTour: Sendable {
    /// Pisten in der Reihenfolge, in der sie gefahren werden (`groupKey`).
    var keys: [String]
    var hops: [SkiNetwork.Hop]
    var time: Double { hops.reduce(0) { $0 + $1.time } }

    /// So viel einer Piste muss auf dem Weg liegen, damit sie als mitgenommen gilt.
    static let passedShare = 0.6

    /// Betriebsschluss: Nach jeder Piste der Runde muss man noch nach Hause kommen.
    struct Limits: Sendable {
        /// Beginn der Runde, Sekunden ab Mitternacht (Ortszeit).
        var start: Double
        /// Betriebsschluss je Lift, Minuten ab Mitternacht.
        var closing: [String: Int]
        var home: WayHome
        /// Reserve auf die reine Fahrzeit (Anstehen, Pausen), wie beim Heimweg.
        var timeFactor = 1.3

        /// Ob man nach `elapsed` Sekunden Fahrzeit an diesem Knoten noch heimkommt.
        func allowsEnd(at node: Int, after elapsed: Double) -> Bool { start + elapsed * timeFactor <= home.latestDeparture(node: node) }

        /// Ob alle Lifte auf diesem Weg noch fahren, wenn man dort ankommt.
        func allows(_ way: [SkiNetwork.Hop], after elapsed: Double) -> Bool {
            var time = elapsed
            for hop in way {
                if case .lift(let key) = hop.kind, let close = closing[key], start + time * timeFactor > Double(close) * 60 { return false }
                time += hop.time
            }
            return true
        }
    }

    /// Runde über höchstens `maxCount` der Pisten `wanted` in höchstens `maxTime` Sekunden reiner Fahrzeit.
    static func plan(in net: SkiNetwork, from start: GeoPoint, wanted: Set<String>, ability: SkiNetwork.Ability, avoiding closed: Set<String> = [],
                     maxTime: Double, maxCount: Int = 12, limits: Limits? = nil) -> PisteTour? {
        let rides = rides(of: wanted.subtracting(closed), in: net, ability: ability)
        var open = Set(rides.keys)
        var tour = PisteTour(keys: [], hops: [])
        var from = net.starts(near: start)
        while tour.keys.count < maxCount, !open.isEmpty, !Task.isCancelled {
            let search = net.search(from: from, ability: ability, avoiding: closed)
            let left = maxTime - tour.time
            var best: (key: String, time: Double)?
            for key in open.sorted() {
                guard let ride = rides[key], ability.allows(ride.difficulty) else { continue }
                let time = search.cost(to: ride.top) + ride.time
                guard time <= left, time < best?.time ?? .infinity else { continue }
                if let limits, !limits.allowsEnd(at: ride.bottom, after: tour.time + time)
                    || !limits.allows(search.hops(to: ride.top, in: net), after: tour.time) { continue }
                best = (key, time)
            }
            guard let best, let ride = rides[best.key] else { break }
            open.remove(best.key)   // vor dem Hinweg, sonst zählt sie doppelt
            tour.append(search.hops(to: ride.top, in: net), rides: rides, open: &open)
            tour.append(ride, open: &open)
            from = [(ride.bottom, 0)]
        }
        return tour.keys.isEmpty ? nil : tour
    }

    /// Fahrzeit bis zum Anfang der ersten neuen Piste, s.
    var timeToFirst: Double {
        hops.prefix { $0.pisteKey == nil || $0.pisteKey != keys.first }.reduce(0) { $0 + $1.time }
    }

    /// Dieselben Pisten in fester Reihenfolge ab hier (Neuplanung unterwegs). Nicht erreichbare fallen weg.
    static func along(_ keys: [String], in net: SkiNetwork, from start: GeoPoint, ability: SkiNetwork.Ability, avoiding closed: Set<String> = []) -> PisteTour? {
        let rides = rides(of: Set(keys).subtracting(closed), in: net, ability: ability)
        var open = Set(rides.keys)
        var tour = PisteTour(keys: [], hops: [])
        var from = net.starts(near: start)
        for key in keys where open.contains(key) {
            guard let ride = rides[key], ability.allows(ride.difficulty) else { continue }
            let search = net.search(from: from, ability: ability, avoiding: closed)
            guard search.cost(to: ride.top).isFinite else { continue }
            tour.append(search.hops(to: ride.top, in: net), rides: [:], open: &open)
            tour.append(ride, open: &open)
            from = [(ride.bottom, 0)]
        }
        return tour.keys.isEmpty ? nil : tour
    }

    // MARK: Teile

    /// Abfahrt über eine ganze Piste.
    private struct Ride {
        var key: String
        var difficulty: PisteDifficulty
        var top: Int
        var bottom: Int
        var hops: [SkiNetwork.Hop]
        var time: Double
        var distance: Double
    }

    private static func rides(of keys: Set<String>, in net: SkiNetwork, ability: SkiNetwork.Ability) -> [String: Ride] {
        keys.reduce(into: [:]) { out, key in
            // Eine Piste besteht oft aus mehreren Wegen, manchmal mit verschiedener Schwierigkeit (nur die passenden zählen). Gefahren wird ab dem Anfang, der am weitesten führt.
            for top in net.pisteTops[key] ?? [] {
                guard let ride = ride(key, from: top, in: net, ability: ability), ride.distance > out[key]?.distance ?? 0 else { continue }
                out[key] = ride
            }
        }
    }

    private static func ride(_ key: String, from top: Int, in net: SkiNetwork, ability: SkiNetwork.Ability) -> Ride? {
        let search = net.search(from: [(top, 0)], along: key, ability: ability)
        guard let bottom = search.farthest else { return nil }
        let hops = search.hops(to: bottom, in: net)
        let own = hops.filter { $0.pisteKey == key }
        guard case .piste(_, let difficulty)? = own.first?.kind else { return nil }
        return Ride(key: key, difficulty: difficulty, top: top, bottom: bottom, hops: hops, time: hops.reduce(0) { $0 + $1.time },
                    distance: own.reduce(0) { $0 + $1.distance })
    }

    private mutating func append(_ ride: Ride, open: inout Set<String>) {
        hops += ride.hops
        keys.append(ride.key)
        open.remove(ride.key)
    }

    /// Hinweg. Liegt eine der gesuchten Pisten zum größten Teil darauf, ist sie damit erledigt.
    private mutating func append(_ way: [SkiNetwork.Hop], rides: [String: Ride], open: inout Set<String>) {
        hops += way
        var passed: [(key: String, distance: Double)] = []
        for hop in way {
            guard let key = hop.pisteKey, open.contains(key) else { continue }
            if let i = passed.firstIndex(where: { $0.key == key }) { passed[i].distance += hop.distance } else { passed.append((key, hop.distance)) }
        }
        for p in passed where p.distance >= Self.passedShare * (rides[p.key]?.distance ?? .infinity) {
            keys.append(p.key)
            open.remove(p.key)
        }
    }
}

nonisolated extension SkiNetwork.Hop {
    var pisteKey: String? { if case .piste(let key, _) = kind { key } else { nil } }
}

nonisolated extension SkiRoute {
    /// Welche dieser Pisten noch vor einem liegen. Wer die halbe Piste gefahren ist, muss nicht noch einmal hinauf.
    func remaining(of keys: [String], along: Double) -> [String] {
        keys.filter { key in
            guard let step = steps.last(where: { $0.key == key }) else { return false }
            return along < step.offset + step.distance / 2
        }
    }
}
