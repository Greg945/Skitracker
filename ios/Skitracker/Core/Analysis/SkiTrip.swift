import Foundation

/// Ein Skiurlaub: mehrere Skitage nah beieinander. Wird nur aus den Daten der Tage abgeleitet, nichts gespeichert.
nonisolated struct SkiTrip: Hashable, Sendable, Identifiable {
    /// Tage des Urlaubs, der früheste zuerst.
    var dayIDs: [UUID]
    var start: Date
    var end: Date

    /// Bleibt gleich, wenn ein weiterer Tag dazukommt.
    var id: UUID { dayIDs[0] }

    /// So viele Kalendertage dürfen zwei Skitage auseinanderliegen (3 = zwei Ruhetage dazwischen).
    /// Wochenend-Skifahrer haben fünf und mehr Tage Abstand und bekommen so keinen „Urlaub“ über Monate.
    static let maxDayDistance = 3

    /// Kalendertage von Anfang bis Ende.
    func calendarDays(_ calendar: Calendar = .current) -> Int {
        (calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0) + 1
    }

    /// Alle Urlaube mit mindestens zwei verschiedenen Kalendertagen, der neueste zuerst.
    static func all(in days: [(id: UUID, date: Date)], calendar: Calendar = .current) -> [SkiTrip] {
        var trips: [SkiTrip] = []
        for day in days.sorted(by: { $0.date < $1.date }) {
            if let last = trips.last,
               let gap = calendar.dateComponents([.day], from: calendar.startOfDay(for: last.end), to: calendar.startOfDay(for: day.date)).day,
               gap <= maxDayDistance {
                trips[trips.count - 1].dayIDs.append(day.id)
                trips[trips.count - 1].end = day.date
            } else {
                trips.append(SkiTrip(dayIDs: [day.id], start: day.date, end: day.date))
            }
        }
        return trips.filter { $0.calendarDays(calendar) > 1 }.reversed()
    }
}

/// Summen und Vergleiche eines Urlaubs.
nonisolated struct TripSummary: Sendable {
    struct Day: Hashable, Sendable, Identifiable {
        var id: UUID
        var date: Date
        var runs: Int
        var descent: Double
        var distance: Double
        var topSpeed: Double
        /// Zeit in Abfahrten, s.
        var skiing: TimeInterval
    }

    private(set) var days: [Day] = []
    private(set) var lifts = 0
    private(set) var time: [SegmentKind: TimeInterval] = [:]
    /// Verschiedene Pisten (`groupKey`) mit Anzahl der Abfahrten.
    private(set) var pistes: [String: Int] = [:]
    /// Pisten, die vor dem Urlaub noch nie gefahren wurden.
    private(set) var newPistes: Set<String> = []
    private(set) var records: RecordBook

    var runs: Int { days.map(\.runs).reduce(0, +) }
    var descent: Double { days.map(\.descent).reduce(0, +) }
    var distance: Double { days.map(\.distance).reduce(0, +) }
    var topSpeed: Double { days.map(\.topSpeed).max() ?? 0 }
    var best: Day? { days.max { $0.descent < $1.descent } }
    /// Verhältnis Fahren zu Anstehen und Liftfahren sagt mehr als die Gesamtzeit.
    func share(_ kind: SegmentKind) -> Double {
        let total = time.values.reduce(0, +)
        return total > 0 ? (time[kind] ?? 0) / total : 0
    }

    /// `distances` und `topSpeeds` wie am Tag gespeichert; `known` = Pisten aus den Tagen vor dem Urlaub.
    init(inputs: [RecordBook.DayInput], distances: [UUID: Double], topSpeeds: [UUID: Double], known: Set<String>) {
        records = RecordBook(days: inputs)
        for input in inputs.sorted(by: { $0.date < $1.date }) {
            let s = DaySummary(segments: input.segments)
            days.append(Day(id: input.id, date: input.date, runs: s.runs.count, descent: input.descent ?? s.runs.map(\.descent).reduce(0, +),
                            distance: distances[input.id] ?? s.runDistance, topSpeed: topSpeeds[input.id] ?? 0, skiing: s.time(.run)))
            lifts += s.lifts.count
            time.merge(s.time, uniquingKeysWith: +)
            pistes.merge(s.pisteCounts, uniquingKeysWith: +)
        }
        newPistes = Set(pistes.keys).subtracting(known)
    }
}
