import Foundation

/// Persönliche Rekorde über alle Skitage (PLAN 3.1, Abschnitt Analyse).
nonisolated struct RecordBook: Sendable {
    /// Was die Rekorde von einem Tag brauchen (ohne Trackpunkte, daher schnell).
    struct DayInput: Sendable {
        var id: UUID
        var date: Date
        var segments: [Segment]
        var maxAltitude: Double?
        /// Höhenmeter bergab des ganzen Tages, wie sie überall in der App stehen (`SkiDayRecord.descent`).
        /// nil = Summe der Abfahrten.
        var descent: Double?
    }

    /// Ein Rekord mit dem Tag, an dem er aufgestellt wurde.
    struct Entry: Hashable, Sendable, Identifiable {
        enum Kind: String, CaseIterable, Sendable {
            case topSpeed, fastestRun, longestRun, biggestRunDescent, mostDescentDay, mostRunsDay, highestPoint
        }
        var kind: Kind
        /// m/s, m oder Anzahl, je nach Art.
        var value: Double
        var dayID: UUID
        var date: Date
        /// Die Abfahrt dazu (falls der Rekord zu einer Abfahrt gehört).
        var segment: Segment?
        var id: Kind { kind }
    }

    /// Bestwerte auf einer Piste.
    struct PisteBest: Hashable, Sendable {
        var count = 0
        /// Höchstgeschwindigkeit, m/s.
        var topSpeed = 0.0
        /// Schnellster Durchschnitt über ein Stück von mindestens `minPisteDistance`, m/s.
        var bestAverage: Double?
        var bestAverageDate: Date?
    }

    /// Kürzeste Abfahrt, die für „schnellste Abfahrt“ zählt, m.
    static let minRunDistance = 500.0
    /// Kürzestes Pistenstück für den Durchschnitts-Bestwert, m.
    static let minPisteDistance = 200.0

    private(set) var entries: [Entry.Kind: Entry] = [:]
    private(set) var pistes: [String: PisteBest] = [:]
    private(set) var lifts: [String: Int] = [:]
    private(set) var totalDescent = 0.0
    private(set) var runCount = 0

    init(days: [DayInput]) {
        for day in days {
            let summary = DaySummary(segments: day.segments)
            runCount += summary.runs.count
            let dayDescent = day.descent ?? summary.runs.map(\.descent).reduce(0, +)
            totalDescent += dayDescent
            consider(.mostDescentDay, dayDescent, day)
            consider(.mostRunsDay, Double(summary.runs.count), day)
            if let alt = day.maxAltitude { consider(.highestPoint, alt, day) }
            for run in summary.runs {
                consider(.topSpeed, run.maxSpeed, day, run)
                consider(.longestRun, run.distance, day, run)
                consider(.biggestRunDescent, run.descent, day, run)
                if run.distance >= Self.minRunDistance { consider(.fastestRun, run.averageSpeed, day, run) }
            }
            for (key, count) in summary.pisteCounts { pistes[key, default: PisteBest()].count += count }
            for (key, count) in summary.liftCounts { lifts[key, default: 0] += count }
            for match in summary.runs.flatMap({ $0.matches ?? [] }) {
                guard let key = match.key else { continue }
                var best = pistes[key, default: PisteBest()]
                best.topSpeed = max(best.topSpeed, match.maxSpeed ?? 0)
                if match.distance >= Self.minPisteDistance, let avg = match.averageSpeed, avg > (best.bestAverage ?? 0) {
                    best.bestAverage = avg
                    best.bestAverageDate = day.date
                }
                pistes[key] = best
            }
        }
    }

    func entry(_ kind: Entry.Kind) -> Entry? { entries[kind] }

    /// Rekorde in fester Reihenfolge (nur vorhandene).
    var orderedEntries: [Entry] { Entry.Kind.allCases.compactMap { entries[$0] } }

    private mutating func consider(_ kind: Entry.Kind, _ value: Double, _ day: DayInput, _ segment: Segment? = nil) {
        guard value > 0, value > (entries[kind]?.value ?? 0) else { return }
        entries[kind] = Entry(kind: kind, value: value, dayID: day.id, date: day.date, segment: segment)
    }
}
