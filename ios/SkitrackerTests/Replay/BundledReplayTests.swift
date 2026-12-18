import Foundation
import Testing
@testable import Skitracker

/// Prüft den mitgelieferten synthetischen Skitag (Tools/make_replay.py).
@MainActor
struct BundledReplayTests {
    private func loadDay() async throws -> ReplayLog {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        #expect(item.isBundled)
        return try await ReplayParser.load(contentsOf: item.url)
    }

    @Test func syntheticDayHasExpectedStructure() async throws {
        let log = try await loadDay()
        #expect(log.header.source == "synthetic")
        #expect(log.truth.filter { $0.kind == .run }.count == 5)
        #expect(log.truth.filter { $0.kind == .lift }.count == 6)
        #expect(log.duration > 3600)

        let offsets = log.entries.map(\.offset)
        #expect(zip(offsets, offsets.dropFirst()).allSatisfy { $0 <= $1 })

        let locations = log.entries.compactMap { if case .location(let r) = $0.event { r } else { nil } }
        #expect(locations.count > 2000)
        #expect(locations.allSatisfy { $0.coordinate.isValid })
        // Alle Punkte liegen in der Silvretta Arena (grobes Rechteck)
        #expect(locations.allSatisfy { (46.9...47.05).contains($0.coordinate.latitude)
            && (10.15...10.4).contains($0.coordinate.longitude) })
    }

    @Test func instantPlaybackDeliversEveryEventInOrder() async throws {
        let log = try await loadDay()
        let source = ReplaySensorSource(log: log, speed: .infinity)
        var count = 0
        var last = Date.distantPast
        var ordered = true
        for await event in source.events() {
            count += 1
            if event.timestamp < last { ordered = false }
            last = event.timestamp
        }
        #expect(count == log.entries.count)
        #expect(ordered)
        #expect(source.progress == 1)
        #expect(!source.isPlaying)
    }
}
