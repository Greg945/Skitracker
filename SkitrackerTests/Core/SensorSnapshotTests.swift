import Foundation
import Testing
@testable import Skitracker

/// Rohwerte, Zähler und Raten für die Entwickler-Ansicht.
struct SensorSnapshotTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func fix(_ s: TimeInterval) -> SensorEvent {
        .location(LocationReading(timestamp: t0.addingTimeInterval(s), coordinate: GeoPoint(latitude: 47, longitude: 10.3),
                                  altitude: 2000, horizontalAccuracy: 5, verticalAccuracy: 3,
                                  speed: 10, speedAccuracy: 0.5, course: 90))
    }

    private func baro(_ s: TimeInterval, _ rel: Double) -> SensorEvent {
        .altitude(AltitudeReading(timestamp: t0.addingTimeInterval(s), relativeAltitude: rel, pressure: 75))
    }

    private func motion(_ s: TimeInterval, _ kind: ActivityReading.Kind) -> SensorEvent {
        .activity(ActivityReading(timestamp: t0.addingTimeInterval(s), kind: kind, confidence: .high))
    }

    @Test func countsAndLatestValues() {
        var snap = SensorSnapshot()
        for e in [fix(0), baro(0.5, 0), fix(1), motion(1.2, .walking), baro(1.5, 1)] { snap.record(e) }
        #expect(snap.locationCount == 2)
        #expect(snap.altitudeCount == 2)
        #expect(snap.activityCount == 1)
        #expect(snap.eventCount == 5)
        #expect(snap.altitude?.relativeAltitude == 1)
        #expect(snap.firstEvent == t0)
        #expect(snap.lastEvent == t0.addingTimeInterval(1.5))
        #expect(snap.locationAge == 0.5)
    }

    @Test func intervalsAndRateConvergeToSensorTiming() throws {
        var snap = SensorSnapshot()
        for i in 0..<40 { snap.record(fix(Double(i))) }
        let interval = try #require(snap.locationInterval)
        #expect(abs(interval - 1) < 0.001)
        #expect(abs((SensorSnapshot.rate(snap.locationInterval) ?? 0) - 1) < 0.001)
        #expect(SensorSnapshot.rate(nil) == nil)
    }

    @Test func verticalSpeedFollowsBarometer() throws {
        var snap = SensorSnapshot()
        // Gondel: 5 m/s bergauf, Barometer alle 0,5 s
        for i in 0..<60 { snap.record(baro(Double(i) * 0.5, Double(i) * 2.5)) }
        let v = try #require(snap.verticalSpeed)
        #expect(abs(v - 5) < 0.01)
    }

    @Test func activitySinceOnlyChangesWithKind() {
        var snap = SensorSnapshot()
        snap.record(motion(0, .walking))
        snap.record(motion(10, .walking))
        #expect(snap.activitySince == t0)
        snap.record(motion(20, .stationary))
        #expect(snap.activitySince == t0.addingTimeInterval(20))
    }

    @Test func duplicateTimestampsDoNotBreakRates() {
        var snap = SensorSnapshot()
        snap.record(baro(1, 0))
        snap.record(baro(1, 3))
        #expect(snap.verticalSpeed == nil)
        #expect(snap.altitudeInterval == nil)
    }
}
