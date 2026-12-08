import Foundation
import SwiftData

/// Einziger Zugang zu gespeicherten Skitagen. Views schreiben nie direkt in SwiftData.
final class DayRepository {
    /// Der Container muss stark gehalten werden: Ein Kontext hält ihn nicht am Leben, und ohne
    /// Container stürzt SwiftData beim nächsten Speichern ab (EXC_BAD_INSTRUCTION).
    let container: ModelContainer
    let context: ModelContext
    /// Auswertung (Abschnitte + Pisten/Lifte). Die App setzt sie mit Skigebietsdaten.
    var analyzer = DayAnalyzer()

    /// Nutzt den Haupt-Kontext, damit `@Query` in den Ansichten Änderungen sofort sieht.
    init(container: ModelContainer) {
        self.container = container
        context = container.mainContext
    }

    // MARK: Lesen

    func allDays() throws -> [SkiDayRecord] {
        try context.fetch(FetchDescriptor<SkiDayRecord>(sortBy: [SortDescriptor(\.startDate, order: .reverse)]))
    }

    func activeDay() throws -> SkiDayRecord? {
        var descriptor = FetchDescriptor<SkiDayRecord>(predicate: #Predicate { $0.isActive })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func day(id: UUID) throws -> SkiDayRecord? {
        var descriptor = FetchDescriptor<SkiDayRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Alle Punkte eines Tages in zeitlicher Reihenfolge.
    func points(of day: SkiDayRecord) -> [TrackPoint] {
        day.chunks.sorted { $0.index < $1.index }.flatMap { TrackPointCodec.decode($0.payload) }
    }

    /// Gespeicherte Abschnitte, falls sie zur aktuellen Erkennung passen.
    func storedSegments(of day: SkiDayRecord) -> [Segment]? {
        guard day.segmentsVersion == DayAnalyzer.version, let data = day.segmentsData else { return nil }
        return try? JSONDecoder().decode([Segment].self, from: data)
    }

    /// Abschnitte eines Tages; berechnet und speichert sie neu, wenn sie fehlen oder veraltet sind.
    func segments(of day: SkiDayRecord) -> [Segment] {
        if let stored = storedSegments(of: day) { return stored }
        let result = analyzer(for: day).analyze(points(of: day))
        try? store(result, in: day)
        return result.segments
    }

    /// Auswertung mit den Schwellwerten des Tages (Skitag oder Testmodus Gehen).
    func analyzer(for day: SkiDayRecord) -> DayAnalyzer { analyzer(for: day.mode) }

    func analyzer(for mode: TrackingMode) -> DayAnalyzer {
        var a = analyzer
        a.tuning = mode.segmentTuning
        return a
    }

    func engine(of day: SkiDayRecord) -> TrackingEngine? {
        day.engineState.flatMap { try? JSONDecoder().decode(TrackingEngine.self, from: $0) }
    }

    // MARK: Schreiben

    func startDay(at date: Date, resortID: String? = nil, mode: TrackingMode = .ski) throws -> SkiDayRecord {
        let day = SkiDayRecord(startDate: date, resortID: resortID)
        day.mode = mode
        context.insert(day)
        try context.save()
        return day
    }

    /// Speichert neue Punkte als Block und den aktuellen Engine-Zustand.
    func append(_ points: [TrackPoint], engine: TrackingEngine, to day: SkiDayRecord) throws {
        if !points.isEmpty {
            let chunk = TrackChunkRecord(index: day.chunks.count, startDate: points[0].timestamp,
                                         pointCount: points.count, payload: TrackPointCodec.encode(points))
            context.insert(chunk)
            chunk.day = day
        }
        apply(engine.metrics, to: day)
        day.engineState = try JSONEncoder().encode(engine)
        try context.save()
    }

    func finish(_ day: SkiDayRecord, engine: TrackingEngine, remaining: [TrackPoint]) throws {
        try append(remaining, engine: engine, to: day)
        day.isActive = false
        day.endDate = engine.metrics.lastDate ?? .now
        day.engineState = nil   // nicht mehr nötig, spart Platz
        try store(analyzer(for: day).analyze(points(of: day)), in: day)
    }

    /// Speichert Abschnitte und die Zähler für die Liste.
    func store(_ result: DayAnalyzer.Result, in day: SkiDayRecord) throws {
        let segments = result.segments
        if let id = result.resortID { day.resortID = id }
        day.segmentsData = try JSONEncoder().encode(segments)
        day.segmentsVersion = DayAnalyzer.version
        day.runCount = segments.count { $0.kind == .run }
        day.liftCount = segments.count { $0.kind == .lift }
        try context.save()
    }

    func delete(_ day: SkiDayRecord) throws {
        context.delete(day)
        try context.save()
    }

    private func apply(_ m: TrackingMetrics, to day: SkiDayRecord) {
        day.distance = m.distance
        day.movingTime = m.movingTime
        day.maxSpeed = m.maxSpeed
        day.ascent = m.ascent
        day.descent = m.descent
        day.maxAltitude = m.maxAltitude
        day.minAltitude = m.minAltitude
        day.pointCount = m.pointCount
        if let first = m.startDate { day.startDate = min(day.startDate, first) }
    }
}
