import Foundation

/// Wartezeiten an den Liften aus den eigenen Skitagen (PLAN Phase 7 „Wartezeiten“).
///
/// Es gibt keine öffentliche Quelle für Live-Wartezeiten in Ischgl; die App lernt sie aus dem
/// eigenen Anstehen: Ein Abschnitt `.queue` direkt vor einer Liftfahrt ist die Wartezeit.
/// Liftfahrten ohne erkanntes Anstehen zählen als 0 (direkt eingestiegen).
nonisolated struct WaitTimes: Sendable {
    struct Sample: Hashable, Sendable {
        var date: Date
        /// Uhrzeit (Stunde 0–23) beim Einstieg in den Lift.
        var hour: Int
        var wait: TimeInterval
        var dayID: UUID
    }

    struct LiftStats: Hashable, Sendable, Identifiable {
        var key: String
        var samples: [Sample]
        var id: String { key }
        var count: Int { samples.count }
        var average: TimeInterval { samples.map(\.wait).reduce(0, +) / Double(max(count, 1)) }
        var median: TimeInterval {
            let s = samples.map(\.wait).sorted()
            guard !s.isEmpty else { return 0 }
            return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
        }
        var longest: TimeInterval { samples.map(\.wait).max() ?? 0 }
        /// Mittlere Wartezeit je Stunde (nur Stunden mit Daten).
        var byHour: [Int: TimeInterval] { WaitTimes.average(samples) }
    }

    /// Je Lift (`Lift.groupKey`), nach mittlerer Wartezeit absteigend.
    private(set) var lifts: [LiftStats] = []
    /// Alle Lifte zusammen je Stunde.
    private(set) var byHour: [Int: TimeInterval] = [:]
    /// Liftfahrten je Stunde.
    private(set) var ridesByHour: [Int: Int] = [:]
    private(set) var total: TimeInterval = 0
    private(set) var liftRides = 0

    init(days: [RecordBook.DayInput], calendar: Calendar = .current) {
        var perLift: [String: [Sample]] = [:]
        var all: [Sample] = []
        for day in days {
            for (i, s) in day.segments.enumerated() where s.kind == .lift && !s.isDownhillRide {
                let wait = i > 0 && day.segments[i - 1].kind == .queue ? day.segments[i - 1].duration : 0
                let sample = Sample(date: s.start, hour: calendar.component(.hour, from: s.start), wait: wait, dayID: day.id)
                all.append(sample)
                total += wait
                liftRides += 1
                if let key = s.primaryKey { perLift[key, default: []].append(sample) }
            }
        }
        lifts = perLift.map { LiftStats(key: $0.key, samples: $0.value.sorted { $0.date < $1.date }) }
            .sorted { ($0.average, $1.key) > ($1.average, $0.key) }
        byHour = Self.average(all)
        ridesByHour = Dictionary(grouping: all, by: \.hour).mapValues(\.count)
    }

    func stats(for key: String) -> LiftStats? { lifts.first { $0.key == key } }

    static func average(_ samples: [Sample]) -> [Int: TimeInterval] {
        Dictionary(grouping: samples, by: \.hour).mapValues { $0.map(\.wait).reduce(0, +) / Double($0.count) }
    }

    /// Ab dieser mittleren Wartezeit gilt eine Stunde als „voll“ (für Tipps).
    static let busyThreshold: TimeInterval = 5 * 60

    /// Die ruhigsten Stunden, z. B. für den Tipp „am besten vor 10 Uhr“. Stunden mit weniger als `minRides` Fahrten sagen nichts aus.
    func quietestHours(limit: Int = 2, minRides: Int = 3) -> [Int] {
        byHour.filter { ridesByHour[$0.key, default: 0] >= minRides }.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(limit).map(\.key).sorted()
    }
}
