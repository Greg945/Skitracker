import Foundation
import Testing
@testable import Skitracker

/// Golden-Test: Die Engine wertet den synthetischen Ischgl-Tag aus und muss die Sollwerte
/// treffen, die `Tools/make_replay.py` aus der rauschfreien Bewegung berechnet hat.
@MainActor
struct TrackingEngineGoldenTests {
    private func run() async throws -> (TrackingEngine, ReplayLog.Expected) {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let expected = try #require(log.header.expected)
        var engine = TrackingEngine()
        for entry in log.entries { engine.process(entry.event) }
        return (engine, expected)
    }

    private func relativeError(_ value: Double, _ expected: Double) -> Double {
        abs(value - expected) / expected
    }

    @Test func distanceWithinFivePercent() async throws {
        let (engine, expected) = try await run()
        print("distance", engine.metrics.distance, "expected", expected.distance)
        #expect(relativeError(engine.metrics.distance, expected.distance) < 0.05)
    }

    @Test func elevationWithinThreePercent() async throws {
        let (engine, expected) = try await run()
        print("descent", engine.metrics.descent, expected.descent, "ascent", engine.metrics.ascent, expected.ascent)
        #expect(relativeError(engine.metrics.descent, expected.descent) < 0.03)
        #expect(relativeError(engine.metrics.ascent, expected.ascent) < 0.03)
    }

    @Test func maxSpeedWithinFivePercentDespiteOutliers() async throws {
        let (engine, expected) = try await run()
        print("max", engine.metrics.maxSpeed, expected.maxSpeed)
        #expect(relativeError(engine.metrics.maxSpeed, expected.maxSpeed) < 0.05)
    }

    @Test func movingTimeAndAltitudeRangeArePlausible() async throws {
        let (engine, expected) = try await run()
        let m = engine.metrics
        print("moving", m.movingTime, expected.movingTime, "rejected", m.rejectedCount)
        #expect(relativeError(m.movingTime, expected.movingTime) < 0.08)
        #expect(m.rejectedCount >= 1)                         // Ausreißer wurden verworfen
        #expect((1370...1430).contains(try #require(m.minAltitude)))
        #expect((2690...2750).contains(try #require(m.maxAltitude)))
        #expect(m.averageMovingSpeed > 3)
    }
}
