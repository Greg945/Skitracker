import Foundation

/// Deine beste Fahrt auf einer Piste in zehn Durchgangszeiten, klein genug zum Teilen (Format in `docs/formats.md`).
///
/// Die Messstellen liegen bei allen Handys gleich: bei 5, 15 … 95 % der Pistenlinie aus dem Skigebiets-Paket. Die Ränder fehlen mit
/// Absicht, denn dort beginnt und endet jeder woanders.
nonisolated struct PisteTime: Codable, Hashable, Sendable {
    /// Beginn der Fahrt, ganze Sekunden seit 1970.
    var t: Int
    /// Höchsttempo auf der Piste, km/h.
    var topSpeed: Int
    /// Länge der Pistenlinie, m: Andere Skigebiets-Daten, andere Messstellen, dann gibt es keinen Vergleich.
    var length: Int
    /// Nummer der ersten erreichten Messstelle (0 bis 9).
    var first: Int
    /// Zeit ab der ersten erreichten Messstelle, Zehntelsekunden. Beginnt mit 0.
    var splits: [Int]

    enum CodingKeys: String, CodingKey { case t, topSpeed = "v", length = "l", first = "i", splits = "s" }

    static let stations = 10
    /// So viele Messstellen muss eine Fahrt am Stück haben (7 von 10 = rund 60 % der Piste), sonst wäre es nur ein Zipfel.
    static let minStations = 7
    /// Kürzere Pisten lohnen keinen Vergleich, m.
    static let minLine = 400.0
    private static let sameLine = 15

    init(t: Int, topSpeed: Int, length: Int, first: Int, splits: [Int]) {
        self.t = t
        self.topSpeed = topSpeed
        self.length = length
        self.first = first
        self.splits = splits
    }

    /// Begrenzt, denn die Werte kommen auch von anderen Geräten.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        splits = try c.decode([Int].self, forKey: .splits)
        first = try c.decode(Int.self, forKey: .first)
        length = try c.decode(Int.self, forKey: .length)
        t = (try? c.decode(Int.self, forKey: .t)) ?? 0
        topSpeed = min(max((try? c.decode(Int.self, forKey: .topSpeed)) ?? 0, 0), 250)
        guard (1...50_000).contains(length), (0..<Self.stations).contains(first), splits.count >= 2, splits.count <= Self.stations - first,
              splits[0] == 0, zip(splits, splits.dropFirst()).allSatisfy({ $0 < $1 }), splits[splits.count - 1] <= 360_000 else {
            throw DecodingError.dataCorruptedError(forKey: .splits, in: c, debugDescription: "Zeiten")
        }
    }

    private var last: Int { first + splits.count - 1 }
    /// Zeit von der ersten bis zur letzten Messstelle, s.
    var seconds: TimeInterval { Double(splits[splits.count - 1]) / 10 }
    /// Zeit je Abschnitt: Damit lassen sich Fahrten vergleichen, die verschieden viel von der Piste haben.
    var pace: Double { Double(splits[splits.count - 1]) / Double(splits.count - 1) }
    var date: Date { Date(timeIntervalSince1970: Double(t)) }

    private func at(_ station: Int) -> Double { Double(splits[station - first]) / 10 }

    enum Part: CaseIterable, Sendable { case top, middle, bottom }

    /// Zwei Fahrten auf dem gemeinsamen Stück. Negativ = die erste (deine) war schneller, s.
    struct Duel: Hashable, Sendable {
        struct Stretch: Hashable, Sendable {
            var part: Part
            var gap: TimeInterval
        }

        var mine: TimeInterval
        var other: TimeInterval
        var length: Double
        var parts: [Stretch]

        var gap: TimeInterval { mine - other }
        /// Wo du am meisten verlierst bzw. gewinnst; nil = nirgends nennenswert.
        var worst: Stretch? { parts.max { $0.gap < $1.gap }.flatMap { $0.gap >= RunDuel.minChange ? $0 : nil } }
        var best: Stretch? { parts.min { $0.gap < $1.gap }.flatMap { $0.gap <= -RunDuel.minChange ? $0 : nil } }
    }

    /// nil, wenn sich beide nicht auf mindestens 300 m vergleichen lassen.
    func duel(against other: PisteTime) -> Duel? {
        guard abs(length - other.length) <= Self.sameLine else { return nil }
        let a = max(first, other.first), b = min(last, other.last)
        let meters = Double(b - a) * Double(length) / Double(Self.stations)
        guard b - a >= 3, meters >= RunDuel.minLength else { return nil }
        func gap(_ from: Int, _ to: Int) -> Double { (at(to) - at(from)) - (other.at(to) - other.at(from)) }
        let one = a + Int((Double(b - a) / 3).rounded()), two = a + Int((Double(b - a) * 2 / 3).rounded())
        return Duel(mine: at(b) - at(a), other: other.at(b) - other.at(a), length: meters,
                    parts: [.init(part: .top, gap: gap(a, one)), .init(part: .middle, gap: gap(one, two)), .init(part: .bottom, gap: gap(two, b))])
    }

    /// Das Beste je Piste aus mehreren Tagen.
    static func merge(_ days: some Sequence<[String: PisteTime]>) -> [String: PisteTime] {
        days.reduce(into: [:]) { out, day in out.merge(day) { $1.pace < $0.pace ? $1 : $0 } }
    }

    /// Die Pistenlinien eines Skigebiets mit ihren Messstellen. Eine Linie wird erst berechnet, wenn sie gebraucht wird.
    struct Course {
        private let resort: Resort
        private var lines: [String: RunDuel.CenterLine?] = [:]

        init(resort: Resort) { self.resort = resort }

        mutating func line(_ key: String) -> RunDuel.CenterLine? {
            if let known = lines[key] { return known }
            var tuning = PisteProfile.Tuning()
            tuning.maxProfiles = 1
            let samples = PisteProfile.all(for: resort.pistes.filter { $0.groupKey == key }, terrain: nil, tuning: tuning).first?.samples ?? []
            let line = RunDuel.CenterLine(along: samples.map(\.coordinate)).flatMap { $0.length >= PisteTime.minLine ? $0 : nil }
            lines.updateValue(line, forKey: key)
            return line
        }

        /// Eine Fahrt auf der Piste `key`; nil, wenn sie zu wenig davon hat.
        mutating func time(_ key: String, _ points: ArraySlice<TrackPoint>) -> PisteTime? {
            guard let line = line(key), let start = points.first else { return nil }
            let p = line.progress(of: points)
            guard p.count >= 2 else { return nil }
            let times: [TimeInterval?] = (0..<PisteTime.stations).map { k in
                let along = (Double(k) + 0.5) / Double(PisteTime.stations) * line.length
                guard let i = p.firstIndex(where: { $0.along >= along }), i > 0 else { return nil }
                let a = p[i - 1], b = p[i]
                return a.time + (b.time - a.time) * (along - a.along) / (b.along - a.along)
            }
            guard let first = times.firstIndex(where: { $0 != nil }) else { return nil }
            let run = times[first...].prefix { $0 != nil }.compactMap { $0 }
            guard run.count >= PisteTime.minStations else { return nil }
            let splits = run.map { Int((($0 - run[0]) * 10).rounded()) }
            guard zip(splits, splits.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
            return PisteTime(t: Int(start.timestamp.timeIntervalSince1970.rounded()), topSpeed: Int(((points.map(\.speed).max() ?? 0) * 3.6).rounded()),
                             length: Int(line.length.rounded()), first: first, splits: splits)
        }

        /// Die besten Fahrten eines Skitags je Piste.
        mutating func times(segments: [Segment], points: [TrackPoint]) -> [String: PisteTime] {
            var all: [[String: PisteTime]] = []
            for run in segments where run.kind == .run {
                for key in Set((run.matches ?? []).compactMap(\.key)) where key.hasPrefix("piste:") {
                    if let part = run.points(on: key, of: points), let time = time(key, part) { all.append([key: time]) }
                }
            }
            return PisteTime.merge(all)
        }
    }
}
