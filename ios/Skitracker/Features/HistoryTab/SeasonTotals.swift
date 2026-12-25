import Foundation
import SwiftData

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
    static func compute(days: [SkiDayRecord], environment: AppEnvironment) async -> SeasonTotals {
        await environment.repository.prepareSegments(of: days)
        var t = SeasonTotals()
        var inputs: [RecordBook.DayInput] = []
        for day in days where day.modelContext != nil {   // inzwischen gelöscht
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
        let all = inputs, resort = environment.defaultResort
        (t.records, t.waits, t.collection) = await Task.detached(priority: .userInitiated) {
            let records = RecordBook(days: all)
            return (records, WaitTimes(days: all), resort.map { PisteCollection(resort: $0, records: records) })
        }.value
        return t
    }
}
