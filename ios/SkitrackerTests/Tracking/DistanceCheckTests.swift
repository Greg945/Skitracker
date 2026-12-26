import Foundation
import Testing
@testable import Skitracker

/// Strecke, wenn der GPS-Chip das Tempo zu niedrig meldet (Skateboard-Test am Redmi, 26.12.2026).
struct DistanceCheckTests {
    private let start = GeoPoint(latitude: 46.98, longitude: 10.32)
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Spielt 10 min mit 1 Hz ab: `position` in m (Ost, Nord), `reported` = gemeldetes Tempo, Orte mit `noise` m Zittern.
    private func distance(noise: Double, position: (Double) -> (east: Double, north: Double), reported: (Double) -> Double) -> Double {
        var random = SeededNormal(seed: 3)
        var engine = TrackingEngine()
        for s in 0...600 {
            let t = Double(s), p = position(t)
            let east = GeoMath.destination(from: start, bearing: 90, distance: p.east + noise * random.next())
            let c = GeoMath.destination(from: east, bearing: 0, distance: p.north + noise * random.next())
            engine.process(.location(LocationReading(timestamp: t0 + t, coordinate: c, altitude: 2000, horizontalAccuracy: 5,
                                                     verticalAccuracy: 4, speed: reported(t), speedAccuracy: 0.8, course: 90)))
        }
        return engine.metrics.distance
    }

    @Test func speedReportedTooLowIsCorrectedByTheStraightLine() {
        // 1800 m geradeaus, der Chip meldet 15 % zu wenig (1530 m)
        let d = distance(noise: 2, position: { (3 * $0, 0) }, reported: { _ in 2.55 })
        #expect(abs(d - 1740) < 70)
    }

    @Test func correctSpeedStaysAsItIs() {
        // Schwünge: 12 m/s bergab, 8 m Ausschlag, 4 s je Schwungpaar
        let w = 2 * Double.pi / 4
        let speed: (Double) -> Double = { hypot(12, 8 * w * cos(w * $0)) }
        let driven = (1...600).reduce(0.0) { $0 + (speed(Double($1 - 1)) + speed(Double($1))) / 2 }
        let turning = distance(noise: 3, position: { (8 * sin(w * $0), -12 * $0) }, reported: speed)
        #expect(abs(turning - driven) < driven * 0.002)
        // geradeaus mit richtigem Tempo und zitternden Orten
        let straight = distance(noise: 3, position: { (12 * $0, 0) }, reported: { _ in 12 })
        #expect(abs(straight - 7200) < 30)
    }

    @Test func wanderingPositionWhileStandingAddsNothing() {
        #expect(distance(noise: 3, position: { (40 * sin($0 / 60), 0.1 * $0) }, reported: { _ in 0 }) == 0)
    }

    @Test func aJumpOrGapStartsOver() {
        var check = DistanceCheck()
        _ = check.add(time: t0, coordinate: start, accuracy: 4, step: 0)
        _ = check.add(time: t0 + 20, coordinate: start, accuracy: 4, step: 50)
        check.reset()
        let far = GeoMath.destination(from: start, bearing: 90, distance: 900)
        let farther = GeoMath.destination(from: far, bearing: 90, distance: 80)
        let first = check.add(time: t0 + 40, coordinate: far, accuracy: 4, step: 0)
        let second = check.add(time: t0 + 70, coordinate: far, accuracy: 4, step: 60)
        let third = check.add(time: t0 + 100, coordinate: farther, accuracy: 4, step: 60)
        #expect(first == 0 && second == 0 && third > 10)
    }

    /// Ein vor dem Update gespeicherter Zustand kennt das Feld noch nicht.
    @Test func olderSavedStatesStayReadable() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(TrackingEngine())) as? [String: Any])
        json.removeValue(forKey: "distanceCheck")
        _ = try JSONDecoder().decode(TrackingEngine.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Normalverteilte Zufallszahlen, bei jedem Lauf dieselben.
    private struct SeededNormal {
        private var state: UInt64
        init(seed: UInt64) { state = seed }

        private mutating func uniform() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (Double(state >> 11) + 0.5) / 9_007_199_254_740_992
        }

        mutating func next() -> Double { sqrt(-2 * log(uniform())) * cos(2 * Double.pi * uniform()) }
    }
}
