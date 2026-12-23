import Foundation

/// Werte eines Fahrers, die seine Crew im Profil sieht: der Winter und der heutige Tag. Reist verschlüsselt im
/// `CrewProfile` mit; der Server merkt nichts davon. Format in `docs/formats.md`.
nonisolated struct CrewStats: Codable, Hashable, Sendable {
    /// Ein einzelner Skitag.
    struct Day: Codable, Hashable, Sendable {
        /// Kalendertag „2026-12-23“ beim Fahrer.
        var day: String
        var runs = 0
        /// m
        var descent = 0.0
        /// m/s
        var topSpeed = 0.0

        enum CodingKeys: String, CodingKey { case day, runs, descent, topSpeed = "top" }

        init(date: Date, runs: Int, descent: Double, topSpeed: Double) {
            day = Self.key(date); self.runs = runs; self.descent = descent.rounded(); self.topSpeed = (topSpeed * 100).rounded() / 100
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = try c.decode(String.self, forKey: .day)
            runs = c.count(.runs)
            descent = c.number(.descent, max: 100_000)
            topSpeed = c.number(.topSpeed, max: 100)
        }

        static func key(_ date: Date, calendar: Calendar = .current) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
    }

    /// Jahr, in dem der Winter beginnt (`SkiSeason.startYear`).
    var winter: Int
    var days = 0
    var runs = 0
    /// Höhenmeter bergab, m.
    var descent = 0.0
    /// m
    var distance = 0.0
    /// m/s
    var topSpeed = 0.0
    /// Gefahrene nummerierte Pisten (über alle Winter) und wie viele es gibt.
    var pistes = 0
    var pisteTotal = 0
    /// Längster Sprung, s.
    var longestAirtime: Double?
    /// Tiefste Kurvenlage, Grad.
    var maxLean: Double?
    var today: Day?

    enum CodingKeys: String, CodingKey {
        case winter, days, runs, descent, distance, topSpeed = "top", pistes, pisteTotal = "of", longestAirtime = "air", maxLean = "lean", today
    }

    init(winter: Int) { self.winter = winter }

    /// Tolerant und begrenzt: Die Werte kommen von einem anderen Gerät.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        winter = min(max(try c.decode(Int.self, forKey: .winter), 2000), 2200)
        days = c.count(.days)
        runs = c.count(.runs)
        descent = c.number(.descent, max: 10_000_000)
        distance = c.number(.distance, max: 100_000_000)
        topSpeed = c.number(.topSpeed, max: 100)
        pistes = c.count(.pistes)
        pisteTotal = c.count(.pisteTotal)
        longestAirtime = c.contains(.longestAirtime) ? c.number(.longestAirtime, max: 60) : nil
        maxLean = c.contains(.maxLean) ? c.number(.maxLean, max: 90) : nil
        today = try? c.decodeIfPresent(Day.self, forKey: .today)
    }

    var completion: Double { pisteTotal > 0 ? min(1, Double(pistes) / Double(pisteTotal)) : 0 }
    var season: SkiSeason { SkiSeason(startYear: winter) }

    /// Der heutige Tag; der von gestern zählt nicht mehr als „heute“.
    func today(at now: Date) -> Day? { today?.day == Day.key(now) ? today : nil }

    /// Laufende Aufzeichnung dazurechnen. `today` enthält dann alles von heute.
    func adding(live date: Date, runs newRuns: Int, descent newDescent: Double, distance newDistance: Double, topSpeed newTop: Double) -> CrewStats {
        var s = self
        let season = SkiSeason(containing: date).startYear
        if season > winter {   // erster Tag eines neuen Winters
            s = CrewStats(winter: season)
            (s.pistes, s.pisteTotal) = (pistes, pisteTotal)
        }
        let before = s.today(at: date)
        if before == nil { s.days += 1 }
        s.runs += newRuns
        s.descent = (s.descent + newDescent).rounded()
        s.distance = (s.distance + newDistance).rounded()
        s.topSpeed = max(s.topSpeed, (newTop * 100).rounded() / 100)
        s.today = Day(date: date, runs: (before?.runs ?? 0) + newRuns, descent: (before?.descent ?? 0) + newDescent,
                      topSpeed: max(before?.topSpeed ?? 0, newTop))
        return s
    }
}

private nonisolated extension KeyedDecodingContainer {
    func number(_ key: Key, max limit: Double) -> Double {
        min(Swift.max((try? decodeIfPresent(Double.self, forKey: key)) ?? 0, 0), limit)
    }
    func count(_ key: Key) -> Int { Int(number(key, max: 1_000_000)) }
}

/// Ein Fahrer in Rangliste und Vergleich: du, ein Freund aus der Crew oder der Beispielfreund.
nonisolated struct CrewRider: Hashable, Sendable, Identifiable {
    /// Du selbst.
    static let me = "me"

    var id: String
    var name: String
    /// Farbe des Avatars als Hex („#3A5BF0“).
    var color: String
    /// nil = noch keine Werte bekommen.
    var stats: CrewStats?
    /// Beispielfreund, der in der App mitfährt.
    var isDemo = false

    var initial: String { name.first.map { String($0).uppercased() } ?? "?" }
}

/// Kopf-an-Kopf zweier Fahrer: je Wert, wer vorne liegt, und der Punktestand.
nonisolated struct HeadToHead: Sendable, Equatable {
    enum Metric: String, CaseIterable, Sendable {
        case completion, descent, topSpeed, runs, airtime, lean
    }

    struct Row: Sendable, Equatable, Identifiable {
        var metric: Metric
        var mine: Double
        var theirs: Double
        var id: Metric { metric }
        /// true = ich vorne, false = der andere, nil = gleich.
        var mineAhead: Bool? { mine == theirs ? nil : mine > theirs }
        var difference: Double { mine - theirs }
    }

    var rows: [Row]
    var myScore: Int { rows.filter { $0.mineAhead == true }.count }
    var theirScore: Int { rows.filter { $0.mineAhead == false }.count }

    init(me: CrewStats, friend: CrewStats) {
        var metrics: [Metric] = [.completion, .descent, .topSpeed, .runs]
        if me.longestAirtime != nil || friend.longestAirtime != nil { metrics.append(.airtime) }
        if me.maxLean != nil || friend.maxLean != nil { metrics.append(.lean) }
        rows = metrics.map { Row(metric: $0, mine: CrewRanking.value(me, $0), theirs: CrewRanking.value(friend, $0)) }
    }
}

/// Rangliste: alle Fahrer nach einem Wert sortiert.
nonisolated enum CrewRanking {
    /// Nur wer Werte aus dem neuesten Winter hat; sonst stünde der letzte Winter gegen drei Tage von diesem.
    static func ranked(_ riders: [CrewRider], by metric: HeadToHead.Metric) -> [CrewRider] {
        let winter = riders.compactMap(\.stats?.winter).max()
        return riders.filter { $0.stats != nil && $0.stats?.winter == winter }
            .sorted { value($0.stats!, metric) > value($1.stats!, metric) }
    }

    static func value(_ s: CrewStats, _ metric: HeadToHead.Metric) -> Double {
        switch metric {
        case .completion: s.completion
        case .descent: s.descent
        case .topSpeed: s.topSpeed
        case .runs: Double(s.runs)
        case .airtime: s.longestAirtime ?? 0
        case .lean: s.maxLean ?? 0
        }
    }

    /// Freunde, die beim Pisten-Anteil vor mir liegen („Alex hat dich überholt“).
    static func ahead(of me: CrewRider, in friends: [CrewRider]) -> [CrewRider] {
        guard let mine = me.stats?.completion else { return [] }
        return friends.filter { ($0.stats?.completion ?? 0) > mine }
    }
}
