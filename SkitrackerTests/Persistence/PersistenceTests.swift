import Foundation
import SwiftData
import Testing
@testable import Skitracker

@MainActor
struct PersistenceTests {
    private func makeRepository() throws -> DayRepository {
        DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
    }

    private func engineWithPoints(_ count: Int, startNorth: Double = 0) -> TrackingEngine {
        var engine = TrackingEngine()
        let projection = LocalProjection(origin: GeoPoint(latitude: 46.98, longitude: 10.31))
        for i in 0..<count {
            engine.process(.location(LocationReading(
                timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(i)),
                coordinate: projection.unproject(east: 0, north: startNorth + Double(i) * 10),
                altitude: 2000, horizontalAccuracy: 5, verticalAccuracy: 5,
                speed: 10, speedAccuracy: 0.5, course: 0)))
        }
        return engine
    }

    @Test func activeDaySurvivesRestartWithEngineState() throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        var engine = engineWithPoints(50)
        try repo.append(engine.drainPoints(), engine: engine, to: day)

        // „Neustart“: aktiven Tag und Engine wieder laden
        let active = try #require(try repo.activeDay())
        #expect(active.id == day.id)
        let restored = try #require(repo.engine(of: active))
        #expect(restored.metrics == engine.metrics)
        #expect(repo.points(of: active).count == 50)
    }

    @Test func finishStoresAllChunksInOrder() throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        var engine = engineWithPoints(30)
        try repo.append(engine.drainPoints(), engine: engine, to: day)
        try repo.append([], engine: engine, to: day)   // leerer Block wird nicht angelegt
        try repo.finish(day, engine: engine, remaining: engine.drainPoints())

        #expect(try repo.activeDay() == nil)
        #expect(day.chunks.count == 1)
        #expect(day.engineState == nil)
        #expect(day.endDate != nil)
        #expect(abs(day.distance - engine.metrics.distance) < 0.001)
        let points = repo.points(of: day)
        #expect(points.map(\.timestamp) == points.map(\.timestamp).sorted())
    }

    @Test func backupRoundTripRestoresDaysOnce() throws {
        let source = try makeRepository()
        let day = try source.startDay(at: .now)
        var engine = engineWithPoints(120)
        try source.finish(day, engine: engine, remaining: engine.drainPoints())
        let data = try BackupService(repository: source).exportData(appVersion: "test")

        let target = try makeRepository()
        let backup = BackupService(repository: target)
        #expect(try backup.importData(data) == 1)
        #expect(try backup.importData(data) == 0)      // zweimal importieren = keine Duplikate
        let imported = try #require(try target.allDays().first)
        #expect(imported.id == day.id)
        #expect(imported.distance == day.distance)
        #expect(target.points(of: imported).count == 120)
        #expect(target.storedSegments(of: imported) != nil)   // Abschnitte neu berechnet
    }

    @Test func staleSegmentsAreRecomputed() throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        var engine = engineWithPoints(120)
        try repo.finish(day, engine: engine, remaining: engine.drainPoints())
        day.segmentsVersion = 0   // so tun, als käme die Erkennung aus einer älteren App-Version
        #expect(repo.storedSegments(of: day) == nil)
        let segments = repo.segments(of: day)
        #expect(!segments.isEmpty)
        #expect(day.segmentsVersion == SegmentDetector.version)
    }

    /// Ein Speicher aus Phase 1 (Schema V1) muss sich ohne Datenverlust öffnen lassen.
    @Test func storeFromSchemaV1Migrates() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Skitracker.store")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID()
        do {
            let schema = Schema(versionedSchema: SkitrackerSchemaV1.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let context = ModelContext(old)
            let day = SkitrackerSchemaV1.SkiDayRecord(id: id, startDate: .now, isActive: false)
            day.distance = 12_345
            context.insert(day)
            try context.save()
        }
        let repo = DayRepository(container: try PersistenceController.makeContainer(url: url))
        let day = try #require(try repo.day(id: id))
        #expect(day.distance == 12_345)
        #expect(day.runCount == 0)
        #expect(day.segmentsData == nil)
    }
}
