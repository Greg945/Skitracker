import Foundation

/// Übernimmt Skitage aus GPX-Dateien: dieselbe Kette wie bei einer Aufzeichnung (Filter, Erkennung, Zuordnung). Vorhandene Tage bleiben.
struct GPXImportService {
    struct Outcome: Equatable {
        var imported = 0
        /// Zu dieser Zeit gibt es schon einen Skitag.
        var known = 0
        /// Keine Abfahrt darin.
        var withoutRuns = 0
        /// Dateien, die nicht gingen, mit Grund.
        var failed: [String] = []

        var text: String {
            var parts: [String] = []
            if imported > 0 { parts.append(imported == 1 ? String(localized: "1 Skitag übernommen.") : String(localized: "\(imported) Skitage übernommen.")) }
            if known > 0 { parts.append(known == 1 ? String(localized: "1 Tag war schon da.") : String(localized: "\(known) Tage waren schon da.")) }
            if withoutRuns > 0 {
                parts.append(withoutRuns == 1 ? String(localized: "1 Tag ohne Abfahrt ausgelassen.") : String(localized: "\(withoutRuns) Tage ohne Abfahrt ausgelassen."))
            }
            return (parts + failed).joined(separator: " ")
        }
    }

    let repository: DayRepository

    func importFiles(at urls: [URL]) async -> Outcome {
        var outcome = Outcome()
        for url in urls {
            do {
                let days = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return GPXImport.days(try GPXImport.read(Data(contentsOf: url)).readings)
                }.value
                for readings in days { try await add(readings, to: &outcome) }
            } catch {
                outcome.failed.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return outcome
    }

    private func isKnown(_ start: Date, _ end: Date) throws -> Bool {
        try repository.allDays().contains { $0.startDate < end && ($0.endDate ?? .now) > start }
    }

    private func add(_ readings: [LocationReading], to outcome: inout Outcome) async throws {
        guard let start = readings.first?.timestamp, let end = readings.last?.timestamp else { return }
        if try isKnown(start, end) { outcome.known += 1; return }
        let analyzer = repository.analyzer(for: .ski)
        let (engine, points, hasRuns) = await Task.detached(priority: .userInitiated) {
            var engine = TrackingEngine()
            for r in readings { engine.process(.location(r)) }
            let points = engine.drainPoints()
            return (engine, points, points.count > 1 && analyzer.analyze(points).segments.contains { $0.kind == .run })
        }.value
        guard hasRuns else { outcome.withoutRuns += 1; return }
        // Zwischen Anlegen und Abschließen nichts anderes: Der Tag soll nie als laufend stehen bleiben.
        let day = try repository.startDay(at: start)
        do {
            try repository.finish(day, engine: engine, remaining: points)
            outcome.imported += 1
        } catch {
            try? repository.delete(day)
            throw error
        }
    }
}
