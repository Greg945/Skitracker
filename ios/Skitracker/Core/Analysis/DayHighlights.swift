import Foundation

/// Was an einem Skitag besonders war: neue Rekorde und zum ersten Mal gefahrene Pisten, für den
/// Rückblick direkt nach dem Beenden.
nonisolated struct DayHighlights: Hashable, Sendable {
    /// Neue Rekorde, verglichen mit allen Tagen davor.
    var records: [RecordBook.Entry]
    /// Pisten mit Nummer, die an diesem Tag zum ersten Mal dabei waren (`Piste.groupKey`).
    var newPistes: [String]
    var isFirstDay: Bool

    static func compute(day: RecordBook.DayInput, before: [RecordBook.DayInput], countedPistes: Set<String>) -> DayHighlights {
        let old = RecordBook(days: before), all = RecordBook(days: before + [day])
        let records = all.orderedEntries.filter { $0.dayID == day.id && $0.value > (old.entry($0.kind)?.value ?? 0) }
        let driven = DaySummary(segments: day.segments).pisteCounts.keys
        let fresh = driven.filter { countedPistes.contains($0) && old.pistes[$0] == nil }
        return DayHighlights(records: before.isEmpty ? [] : records,
                             newPistes: fresh.sorted { $0.localizedStandardCompare($1) == .orderedAscending },
                             isFirstDay: before.isEmpty)
    }
}
