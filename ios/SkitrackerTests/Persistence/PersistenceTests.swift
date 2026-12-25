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

    /// Gondel ins Tal und Heimfahrt im Auto sind kein Skifahren; zweimal speichern ändert nichts mehr.
    @Test func dayTotalsCountOnlySkiing() throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        day.isActive = false
        day.distance = 30_000; day.ascent = 1_150; day.descent = 1_700; day.maxSpeed = 25
        func part(_ kind: SegmentKind, _ i: Int, distance: Double, ascent: Double, descent: Double, top: Double) -> Segment {
            var s = Segment(kind: kind, start: day.startDate + Double(i) * 600, end: day.startDate + Double(i + 1) * 600,
                            startIndex: i, endIndex: i, startAltitude: 2000, endAltitude: 2000)
            s.distance = distance; s.ascent = ascent; s.descent = descent; s.maxSpeed = top
            return s
        }
        let segments = [part(.lift, 0, distance: 3_000, ascent: 1_000, descent: 0, top: 6), part(.run, 1, distance: 4_000, ascent: 0, descent: 700, top: 18),
                        part(.lift, 2, distance: 3_000, ascent: 0, descent: 900, top: 6), part(.other, 3, distance: 20_000, ascent: 150, descent: 100, top: 25)]
        for _ in 0..<2 {
            try repo.store(.init(segments: segments), in: day)
            #expect(day.descent == 700)
            #expect(day.ascent == 1_000)
            #expect(day.distance == 10_000)
            #expect(day.maxSpeed == 18)
            #expect(day.runCount == 1 && day.liftCount == 2)
        }
    }

    /// Auch an einem gewöhnlichen Tag: Der Tag zeigt die Summe seiner Abfahrten, das Schieben zum Lift zählt nicht.
    @Test func dayDescentIsTheSumOfItsRuns() throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        day.isActive = false
        day.descent = 1_260; day.ascent = 1_300
        let segments = [(SegmentKind.run, 700.0), (.walk, 60), (.run, 500)].enumerated().map { i, part in
            var s = Segment(kind: part.0, start: day.startDate + Double(i) * 600, end: day.startDate + Double(i + 1) * 600,
                            startIndex: i, endIndex: i, startAltitude: 2000, endAltitude: 2000)
            s.descent = part.1
            return s
        }
        try repo.store(.init(segments: segments), in: day)
        #expect(day.descent == 1_200)
        #expect(day.ascent == 1_300)
    }

    @Test func outdatedDaysAreEvaluatedAgainOnce() async throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        var engine = engineWithPoints(50)
        try repo.finish(day, engine: engine, remaining: engine.drainPoints())
        #expect(await repo.refreshOutdatedDays() == 0)
        day.segmentsVersion = DayAnalyzer.version - 1
        #expect(await repo.refreshOutdatedDays() == 1)
        #expect(repo.storedSegments(of: day) != nil)
        #expect(await repo.refreshOutdatedDays() == 0)
    }

    /// Im Hintergrund geladen kommt dasselbe heraus wie direkt gelesen, auch nach einer Korrektur und nach einem Update.
    @Test func loadedTrackMatchesTheStoredDay() async throws {
        let repo = try makeRepository()
        let day = try repo.startDay(at: .now)
        var engine = engineWithPoints(300)
        try repo.finish(day, engine: engine, remaining: engine.drainPoints())
        await repo.prepareSegments(of: [day])
        let whole = await repo.track(of: day)
        #expect(whole.points == repo.points(of: day))
        #expect(whole.segments == repo.segments(of: day))
        #expect(whole.points.count == 300)

        var edits = DayEdits()
        edits.trimEnd = whole.points[200].timestamp
        try repo.setEdits(edits, for: day)
        async let first = repo.track(of: day)
        async let second = repo.track(of: day)
        let (a, b) = await (first, second)
        #expect(a.points.count < 300)
        #expect(a.points == b.points)
        #expect(a.points == repo.points(of: day))
        #expect(a.segments == repo.segments(of: day))

        try repo.setEdits(DayEdits(), for: day)
        #expect(await repo.track(of: day).points.count == 300)
        day.segmentsVersion = DayAnalyzer.version - 1
        #expect(repo.storedSegments(of: day) == nil)
    }

    @Test func automaticBackupsKeepTheMostCompleteOne() {
        func name(_ day: Int) -> String { "Skitracker-Auto-2027-01-0\(day)-1700.json" }
        // Tag 4 bis 6 nach einem Datenverlust: viel kleiner
        let files = [name(1): 800, name(2): 900, name(3): 1000, name(4): 100, name(5): 200, name(6): 300, "Skitracker-Backup-2027.json": 5]
        #expect(AutoBackupService.outdated(files) == [name(1), name(2)])
        #expect(AutoBackupService.outdated([name(1): 1, name(2): 2, name(3): 3, name(4): 4]) == [name(1)])
        #expect(AutoBackupService.outdated([name(1): 9]).isEmpty)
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

    @Test func warnsOnlyWhenStorageIsLow() {
        #expect(StorageSpace.warning(available: nil) == nil)
        #expect(StorageSpace.warning(available: 5_000_000_000) == nil)
        #expect(StorageSpace.warning(available: 250_000_000)?.contains("Schaff vor dem Skitag") == true)
        #expect(StorageSpace.warning(available: 50_000_000)?.contains("nicht mitgeschrieben") == true)
    }

    /// Aus einer Datei (neben dem Hauptthread) kommt dasselbe heraus wie direkt.
    @Test func backupImportFromFile() async throws {
        let source = try makeRepository()
        let day = try source.startDay(at: .now)
        var engine = engineWithPoints(120)
        try source.finish(day, engine: engine, remaining: engine.drainPoints())
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        try BackupService(repository: source).exportData(appVersion: "test").write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let target = try makeRepository()
        let backup = BackupService(repository: target)
        #expect(try await backup.importFile(at: url) == 1)
        #expect(try await backup.importFile(at: url) == 0)
        let imported = try #require(try target.allDays().first)
        #expect(target.points(of: imported).count == 120)
        #expect(target.storedSegments(of: imported) != nil)
    }

    /// Unlesbare Punkte: Der Tag wird gemeldet statt leer angelegt, ein guter Stand lässt sich danach noch einspielen.
    @Test func unreadableBackupDayDoesNotBlockAGoodOne() throws {
        let source = try makeRepository()
        let day = try source.startDay(at: .now)
        var engine = engineWithPoints(120)
        try source.finish(day, engine: engine, remaining: engine.drainPoints())
        let good = try BackupService(repository: source).makeFile(appVersion: "test")
        var broken = good
        broken.days[0].points = Data([99, 1, 2, 3])

        let target = try makeRepository()
        let backup = BackupService(repository: target)
        #expect(try backup.importData(BackupService.encode(broken)) == 0)
        #expect(backup.unreadableDays.count == 1)
        #expect(try target.allDays().isEmpty)
        #expect(try backup.importData(BackupService.encode(good)) == 1)
        #expect(backup.unreadableDays.isEmpty)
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
        #expect(day.segmentsVersion == DayAnalyzer.version)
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

    /// Speicher aus Version 3.5 (Schema V4) mit Punkten und fusionierter Abfahrt: nichts geht verloren,
    /// und der Tag lässt sich danach korrigieren.
    @Test func storeFromSchemaV4KeepsPointsAndFusedRuns() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Skitracker.store")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID(), start = Date(timeIntervalSince1970: 1_797_940_800)
        // Groß genug, dass SwiftData die Blöcke in eigene Dateien auslagert
        let points = (0..<6000).map { i in
            TrackPoint(timestamp: start.addingTimeInterval(Double(i)), coordinate: GeoPoint(latitude: 46.98 + Double(i) * 1e-6, longitude: 10.31),
                       altitude: 2500 - Double(i) * 0.1, speed: 8, horizontalAccuracy: 5)
        }
        let payload = TrackPointCodec.encode(points), fused = Data(repeating: 7, count: 300_000)
        do {
            let schema = Schema(versionedSchema: SkitrackerSchemaV4.self)
            let context = ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)]))
            let day = SkitrackerSchemaV4.SkiDayRecord(id: id, startDate: start, isActive: false)
            day.distance = 48_000; day.descent = 600; day.pointCount = points.count; day.note = "Pulver"
            context.insert(day)
            let chunk = SkitrackerSchemaV4.TrackChunkRecord(index: 0, startDate: start, pointCount: points.count, payload: payload)
            chunk.day = day
            context.insert(chunk)
            let run = SkitrackerSchemaV4.FusedRunRecord(startDate: start, endDate: start.addingTimeInterval(60), algorithmVersion: 5, payload: fused)
            run.day = day
            context.insert(run)
            try context.save()
        }
        do {
            let repo = DayRepository(container: try PersistenceController.makeContainer(url: url))
            let day = try #require(try repo.day(id: id))
            #expect(day.distance == 48_000 && day.descent == 600 && day.note == "Pulver" && day.edits.isEmpty)
            #expect(repo.storedPoints(of: day) == TrackPointCodec.decode(payload))
            #expect(day.fusedRuns.map(\.payload) == [fused])
            var edits = DayEdits()
            edits.trimEnd = start.addingTimeInterval(3000)
            try repo.setEdits(edits, for: day)
        }
        // Noch einmal öffnen: Die Korrektur ist gespeichert, die Punkte sind vollständig.
        let repo = DayRepository(container: try PersistenceController.makeContainer(url: url))
        let day = try #require(try repo.day(id: id))
        #expect(day.edits.isTrimmed)
        #expect(repo.storedPoints(of: day).count == points.count)
    }
}
