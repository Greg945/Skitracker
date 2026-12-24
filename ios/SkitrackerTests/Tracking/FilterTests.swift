import Foundation
import Testing
@testable import Skitracker

struct FilterTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let base = GeoPoint(latitude: 46.98, longitude: 10.31)

    private func fix(_ s: TimeInterval, north: Double = 0, acc: Double = 5, speed: Double? = nil,
                     alt: Double? = 2000) -> LocationReading {
        let p = LocalProjection(origin: base).unproject(east: 0, north: north)
        return LocationReading(timestamp: t0.addingTimeInterval(s), coordinate: p, altitude: alt,
                               horizontalAccuracy: acc, verticalAccuracy: 5, speed: speed,
                               speedAccuracy: speed == nil ? nil : 0.5, course: nil)
    }

    @Test func rejectsBadAccuracyJumpsAndOldPoints() {
        var f = LocationFilter()
        let tuning = TrackingTuning.standard
        #expect(f.accept(fix(0), tuning: tuning) == nil)
        #expect(f.accept(fix(1, north: 10, acc: 80), tuning: tuning) == .accuracy)
        #expect(f.accept(fix(2, north: 500), tuning: tuning) == .jump)       // 250 m/s
        #expect(f.accept(fix(-1, north: 1), tuning: tuning) == .outOfOrder)
        #expect(f.accept(fix(3, north: 30), tuning: tuning) == nil)          // 10 m/s ok
        #expect(f.rejectedCount == 3)
    }

    @Test func recoversFromAWrongLocation() {
        var f = LocationFilter()
        let tuning = TrackingTuning.standard
        _ = f.accept(fix(0, north: 5000), tuning: tuning)   // falscher erster Ort, 5 km daneben
        #expect(f.accept(fix(1), tuning: tuning) == .jump)
        #expect(f.accept(fix(2, north: 10), tuning: tuning) == .jump)
        #expect(f.accept(fix(3, north: 20), tuning: tuning) == nil)
        #expect(f.movedAfterJump == true)
        #expect(f.accept(fix(4, north: 30), tuning: tuning) == nil)
        #expect(f.movedAfterJump == false)
    }

    @Test func confirmedJumpAddsNoDistance() {
        var engine = TrackingEngine()
        for s in 0..<30 { engine.process(.location(fix(TimeInterval(s), north: 5000, speed: 0.1))) }
        for s in 30..<60 { engine.process(.location(fix(TimeInterval(s), north: Double(s - 30) * 10, speed: 10))) }
        #expect(engine.metrics.distance > 200)
        #expect(engine.metrics.distance < 320)
    }

    @Test func accurateSpeedShowsAtOnceAndPoorSpeedIsAveraged() {
        func current(after accuracy: Double) -> Double {
            var e = SpeedEstimator()
            for s in 0..<10 { e.add(rawSpeed: 10, accuracy: accuracy, at: t0.addingTimeInterval(Double(s)), tuning: .standard) }
            e.add(rawSpeed: 14, accuracy: accuracy, at: t0.addingTimeInterval(10), tuning: .standard)
            return e.current
        }
        #expect(current(after: 0.3) > 13.7)
        #expect((11.5...13).contains(current(after: 1.8)))
    }

    @Test func standingStillAddsNoDistance() {
        var engine = TrackingEngine()
        // 10 Minuten Stillstand mit 3 m GPS-Zittern
        for s in 0..<600 {
            let jitter = Double((s * 7919) % 7) - 3
            engine.process(.location(fix(TimeInterval(s), north: jitter, speed: 0.2)))
        }
        #expect(engine.metrics.distance < 1)
        #expect(engine.metrics.movingTime == 0)
    }

    @Test func singleSpeedSpikeDoesNotSetMaxSpeed() {
        var engine = TrackingEngine()
        var north = 0.0
        for s in 0..<60 {
            let v = s == 30 ? 40.0 : 15.0     // ein einzelner Ausreißer mit 144 km/h
            north += 15
            engine.process(.location(fix(TimeInterval(s), north: north, speed: v)))
        }
        #expect(engine.metrics.maxSpeed < 16)
        #expect(engine.metrics.maxSpeed > 14)
    }

    @Test func barometerDrivesElevationAndGPSFixesOffset() {
        var engine = TrackingEngine()
        engine.process(.location(fix(0, alt: 2300)))
        // 100 m Abstieg laut Barometer, GPS-Höhe zappelt
        for s in 1...100 {
            engine.process(.altitude(AltitudeReading(timestamp: t0.addingTimeInterval(TimeInterval(s)),
                                                    relativeAltitude: -Double(s), pressure: nil)))
        }
        #expect(abs(engine.metrics.descent - 100) < 3)
        #expect(engine.metrics.ascent == 0)
        #expect(abs((engine.metrics.currentAltitude ?? 0) - 2200) < 3)
    }

    @Test func elevationHysteresisIgnoresNoise() {
        var counter = ElevationCounter()
        for i in 0..<200 { counter.add(2000 + (i.isMultiple(of: 2) ? 0.8 : -0.8), hysteresis: 2) }
        #expect(counter.ascent == 0)
        #expect(counter.descent == 0)
    }

    @Test func engineStateRoundTripsThroughJSON() throws {
        var engine = TrackingEngine()
        for s in 0..<20 { engine.process(.location(fix(TimeInterval(s), north: Double(s) * 10, speed: 10))) }
        _ = engine.drainPoints()
        let restored = try JSONDecoder().decode(TrackingEngine.self, from: JSONEncoder().encode(engine))
        #expect(restored == engine)
        var a = engine, b = restored
        a.process(.location(fix(20, north: 200, speed: 10)))
        b.process(.location(fix(20, north: 200, speed: 10)))
        #expect(a.metrics == b.metrics)
    }
}
