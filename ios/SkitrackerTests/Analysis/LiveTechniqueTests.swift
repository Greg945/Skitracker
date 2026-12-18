import Foundation
import Testing
@testable import Skitracker

struct LiveTechniqueTests {
    private func point(_ s: Double, speed: Double = 15, motion: PointMotion?) -> TrackPoint {
        TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + s),
                   coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2000,
                   speed: speed, horizontalAccuracy: 5, motion: motion)
    }

    @Test func accumulatesDayValuesAndCurrentLean() {
        var t = LiveTechnique()
        t.add(point(0, motion: PointMotion(yawRate: 0.654, turnSwitches: 1, maxG: 1.4)))
        t.add(point(1, motion: PointMotion(yawRate: -0.3, turnSwitches: 1, maxG: 2.1, airtime: 0.6)))
        #expect(t.isCurrent())
        #expect(t.currentLean! < 0)                  // Rechtskurve
        #expect(abs(t.maxLean - 45) < 0.5)
        #expect(t.turns == 2 && t.jumps == 1)
        #expect(t.maxG == 2.1 && t.longestAirtime == 0.6)
    }

    @Test func currentValuesExpireWithoutMotion() {
        var t = LiveTechnique()
        t.add(point(0, motion: PointMotion(yawRate: 0.4)))
        t.add(point(10, speed: 3, motion: nil))       // Lift: Sensoren aus
        #expect(!t.isCurrent())
        #expect(t.hasData)
    }

    @Test func slowTurnsDoNotCount() {
        var t = LiveTechnique()
        t.add(point(0, speed: 1, motion: PointMotion(yawRate: 0.4, turnSwitches: 3)))
        #expect(t.turns == 0 && t.currentLean == nil)
    }

    @Test func rebuildFromPointsMatchesIncremental() {
        let points = (0..<10).map { point(Double($0), motion: PointMotion(yawRate: $0 % 2 == 0 ? 0.3 : -0.3, turnSwitches: 1)) }
        var t = LiveTechnique()
        points.forEach { t.add($0) }
        #expect(LiveTechnique(points: points) == t)
    }
}
