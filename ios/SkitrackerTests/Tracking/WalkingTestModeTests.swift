import Foundation
import Testing
@testable import Skitracker

/// Testmodus Gehen: Die Erkennung soll schon bei Gehtempo Abfahrten und „Lifte“ liefern.
struct WalkingTestModeTests {
    private typealias Builder = SegmentDetectorTests.Builder

    private func kinds(_ b: Builder, _ mode: TrackingMode) -> [SegmentKind] {
        SegmentDetector.detect(b.points, tuning: mode.segmentTuning).map(\.kind)
    }

    @Test func walkingRoundDetectsRunsAndLifts() {
        var b = Builder()
        b.walk(180)                      // flach gehen → „Abfahrt“
        b.stand(90)                      // Ampel/Pause
        b.walk(240, climb: 0.1)          // bergauf: 24 m → „Lift“
        b.walk(200, climb: -0.08)        // bergab → „Abfahrt“
        b.stand(60)
        #expect(kinds(b, .walkingTest) == [.run, .queue, .lift, .run, .pause])
    }

    @Test func sameWalkIsNothingInSkiMode() {
        var b = Builder()
        b.walk(180); b.stand(90); b.walk(240, climb: 0.1); b.walk(200, climb: -0.08); b.stand(60)
        let ski = kinds(b, .ski)
        #expect(!ski.contains(.run) && !ski.contains(.lift))
    }

    @Test func skiModeTuningIsUnchanged() {
        #expect(TrackingMode.ski.segmentTuning == .standard)
        #expect(TrackingMode.ski.trackingTuning == .standard)
    }

    @Test func walkingSpeedCountsAsDistance() {
        var engine = TrackingEngine(tuning: TrackingMode.walkingTest.trackingTuning)
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let projection = LocalProjection(origin: GeoPoint(latitude: 48, longitude: 11))
        for s in 0..<120 {
            engine.process(.location(LocationReading(
                timestamp: t0 + Double(s), coordinate: projection.unproject(east: Double(s) * 0.8, north: 0),
                altitude: 520, horizontalAccuracy: 8, verticalAccuracy: 6, speed: 0.8, speedAccuracy: 0.3, course: 90)))
        }
        #expect(abs(engine.metrics.distance - 95) < 5)
        var ski = TrackingEngine()
        for s in 0..<120 {
            ski.process(.location(LocationReading(
                timestamp: t0 + Double(s), coordinate: projection.unproject(east: Double(s) * 0.8, north: 0),
                altitude: 520, horizontalAccuracy: 8, verticalAccuracy: 6, speed: 0.8, speedAccuracy: 0.3, course: 90)))
        }
        #expect(ski.metrics.distance == 0)
    }

    /// Gehtest vom 26.12.2026: Leichtes Bergauf galt als „Lift“, das gedrosselte GPS ließ je ~35 s Weg aus. Am Skitag spart es weiter.
    @Test func neverThrottlesTheGPSInALift() {
        func climb(_ mode: TrackingMode, rate: Double) -> PowerPolicy {
            var tuning = mode.powerTuning
            tuning.vertical.usesBarometer = false
            var settings = PowerSettings()
            settings.profile = .technique
            var policy = PowerPolicy(settings: settings, tuning: tuning)
            let base = GeoPoint(latitude: 46.98, longitude: 10.32), t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
            for s in 0...150 {
                _ = policy.process(.location(LocationReading(
                    timestamp: t0 + Double(s), coordinate: GeoMath.destination(from: base, bearing: 90, distance: 1.4 * Double(s)),
                    altitude: 2000 + rate * Double(s), horizontalAccuracy: 4, verticalAccuracy: 3, speed: 1.4, speedAccuracy: 0.5, course: 90)))
            }
            return policy
        }
        let walking = climb(.walkingTest, rate: 0.2)
        #expect(walking.state == .lift)
        #expect(walking.configuration == walking.plan.runGPS)
        let skiing = climb(.ski, rate: 1.5)
        #expect(skiing.state == .lift)
        #expect(skiing.configuration == skiing.plan.liftGPS)
    }

    @MainActor @Test func modeIsStoredWithTheDay() throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let day = try repo.startDay(at: .now, mode: .walkingTest)
        #expect(day.mode == .walkingTest)
        #expect(repo.analyzer(for: day).tuning == TrackingMode.walkingTest.segmentTuning)
    }

    @Test func oldPowerSettingsKeepTheirValues() throws {
        let old = #"{"profile":"precise","throttleInLift":false,"autoPause":true,"customAccuracy":"best","customDistanceFilter":7}"#
        let s = try JSONDecoder().decode(PowerSettings.self, from: Data(old.utf8))
        #expect(s.profile == .precise)
        #expect(s.throttleInLift == false)
        #expect(s.customDistanceFilter == 7)
        #expect(s.motionAnalysis)
    }
}
