import Foundation

/// Summen, Rekorde, Pisten-Sammlung und Wartezeiten über alle Skitage, dazu je Tag das grobe
/// Tagesrelief für die Liste. Einmal berechnet, von „Berg“ und „Saison“ genutzt.
struct SeasonTotals {
    var days = 0
    var runs = 0
    var lifts = 0
    var distance = 0.0
    var descent = 0.0
    var records = RecordBook(days: [])
    var collection: PisteCollection?
    var waits = WaitTimes(days: [])
    var reliefs: [UUID: [DayRelief.Sample]] = [:]

    /// Testmodus-Tage (Gehen) zählen nicht in Summen und Rekorden, bekommen aber ein Relief.
    @MainActor
    static func compute(days: [SkiDayRecord], environment: AppEnvironment) -> SeasonTotals {
        var t = SeasonTotals()
        var inputs: [RecordBook.DayInput] = []
        for day in days {
            let segments = environment.repository.segments(of: day)
            t.reliefs[day.id] = DayRelief.samples(segments: segments)
            guard day.mode == .ski else { continue }
            let summary = DaySummary(segments: segments)
            t.days += 1
            t.runs += summary.runs.count
            t.lifts += summary.lifts.count
            t.distance += day.distance
            t.descent += day.descent
            inputs.append(.init(id: day.id, date: day.startDate, segments: segments, maxAltitude: day.maxAltitude,
                                descent: day.descent))
        }
        t.records = RecordBook(days: inputs)
        t.waits = WaitTimes(days: inputs)
        if let resort = environment.defaultResort { t.collection = PisteCollection(resort: resort, records: t.records) }
        return t
    }
}
