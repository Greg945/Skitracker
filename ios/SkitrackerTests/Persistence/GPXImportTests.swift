import Foundation
import Testing
@testable import Skitracker

@MainActor
struct GPXImportTests {
    private func readings() throws -> [LocationReading] {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        return try ReplayParser.parse(Data(contentsOf: item.url)).entries.compactMap { if case .location(let r) = $0.event { r } else { nil } }
    }

    private func gpx(_ readings: [LocationReading], shift: TimeInterval = 0, extra: (LocationReading) -> String = { _ in "" }) -> Data {
        let time = ISO8601DateFormatter()
        let points = readings.map { r in
            "<trkpt lat=\"\(r.coordinate.latitude)\" lon=\"\(r.coordinate.longitude)\"><ele>\(r.altitude ?? 0)</ele>"
                + "<time>\(time.string(from: r.timestamp + shift))</time>\(extra(r))</trkpt>"
        }
        return Data(("<gpx creator=\"Test\" xmlns=\"http://www.topografix.com/GPX/1/1\" xmlns:x=\"http://x\"><trk><trkseg>"
            + points.joined() + "</trkseg></trk></gpx>").utf8)
    }

    @Test func speedCountsOnlyWhenItFitsThePositions() throws {
        let all = try readings()
        let meters = try GPXImport.read(gpx(all) { "<extensions><x:speed>\($0.speed ?? 0)</x:speed></extensions>" })
        let kilometers = try GPXImport.read(gpx(all) { "<extensions><x:gps speed=\"\(($0.speed ?? 0) * 3.6)\"/></extensions>" })
        let nonsense = try GPXImport.read(gpx(all) { _ in "<x:speed>99</x:speed>" })
        let fast = try #require(all.indices.max { (all[$0].speed ?? 0) < (all[$1].speed ?? 0) })
        #expect(abs((meters.readings[fast].speed ?? 0) - (all[fast].speed ?? -1)) < 0.01)
        #expect(abs((kilometers.readings[fast].speed ?? 0) - (all[fast].speed ?? -1)) < 0.01)
        #expect(nonsense.readings.allSatisfy { $0.speed == nil && $0.speedAccuracy == nil })
        #expect(meters.creator == "Test")
    }

    @Test func unusableFilesSayWhy() {
        func error(_ text: String) -> GPXImport.ImportError? {
            do { _ = try GPXImport.read(Data(text.utf8)); return nil } catch { return error as? GPXImport.ImportError }
        }
        #expect(error("kein xml") == .unreadable)
        #expect(error("<html></html>") == .unreadable)
        #expect(error("<gpx><trkpt lat=\"47\" lon=\"10\"><ele>1</ele></trkpt></gpx>") == .noTimes)
        #expect(error("<gpx><trkpt lat=\"47\" lon=\"10\"><time>2026-01-02T10:00:00Z</time></trkpt></gpx>") == .noAltitudes)
    }

    /// Zwei Tage in zwei Dateien; dieselbe Datei noch einmal ändert nichts.
    @Test func importsEachDayOnce() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let all = try readings()
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appending(path: "a.gpx"), second = dir.appending(path: "b.gpx"), broken = dir.appending(path: "c.gpx")
        try gpx(all).write(to: first)
        try gpx(all, shift: -86_400).write(to: second)
        try Data("x".utf8).write(to: broken)
        let service = GPXImportService(repository: repo)
        let outcome = await service.importFiles(at: [first, second, broken])
        #expect(outcome.imported == 2 && outcome.known == 0 && outcome.failed.count == 1)
        let days = try repo.allDays()
        #expect(days.count == 2 && days.allSatisfy { !$0.isActive && $0.runCount == 5 })
        let again = await service.importFiles(at: [first])
        #expect(again.imported == 0 && again.known == 1)
        #expect(try repo.allDays().count == 2)
    }
}
