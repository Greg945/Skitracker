import Foundation
import SwiftData
import Testing
@testable import Skitracker

@MainActor
struct TrackingServiceTests {
    private func makeService() async throws -> (TrackingService, DayRepository, ReplayLog) {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let service = TrackingService(repository: repo) {
            [ReplaySensorSource(log: log, speed: .infinity)]
        }
        return (service, repo, log)
    }

    @Test func replayDayIsRecordedAndSavedWhenSourceEnds() async throws {
        let (service, repo, log) = try await makeService()
        await service.start()
        #expect(service.isRecording)

        // Warten, bis das sofortige Replay durch ist und der Dienst den Tag abschließt.
        for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        #expect(service.state == .idle)

        let days = try repo.allDays()
        #expect(days.count == 1)
        let day = try #require(days.first)
        #expect(!day.isActive)
        let expected = try #require(log.header.expected)
        #expect(abs(day.distance - expected.distance) / expected.distance < 0.05)
        #expect(day.pointCount == repo.points(of: day).count)
        #expect(day.chunks.count >= 1)
        // Abschnitte wurden beim Beenden erkannt und gespeichert.
        #expect(day.runCount == expected.runs)
        #expect(day.liftCount == expected.lifts)
        #expect(repo.storedSegments(of: day)?.isEmpty == false)
    }

    @Test func restoreResumesActiveDay() async throws {
        let (service, repo, _) = try await makeService()
        let day = try repo.startDay(at: .now)   // simuliert: App wurde während der Aufnahme beendet
        await service.restoreIfNeeded()
        #expect(service.activeDayID == day.id)
        #expect(service.resumedAfterRestart)
        service.stop()
        #expect(try repo.activeDay() == nil)
    }
}
