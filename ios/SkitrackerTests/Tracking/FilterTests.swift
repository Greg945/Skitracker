import Foundation
import Testing
@testable import Skitracker

struct FilterTests {
    /// Ein Funkloch zählt mindestens die Luftlinie und nie viel mehr.
    @Test func distanceInGapsStaysNearTheStraightLine() {
        // Kurze Schritte: Tempo × Zeit gilt
        #expect(GapDistance.limited(driven: 20, straight: 12, duration: 1) == 20)
        // Schnell hinein und hinaus, dazwischen angehalten
        #expect(GapDistance.limited(driven: 1200, straight: 400, duration: 60) == 600)
        // Langsam hinein und hinaus, dazwischen gefahren
        #expect(GapDistance.limited(driven: 60, straight: 400, duration: 60) == 400)
        // Falscher Ort: 5 km in 60 s
        #expect(GapDistance.limited(driven: 600, straight: 5000, duration: 60) == 600)
        #expect(GapDistance.afterLongGap(straight: 840, duration: 140) == 840)
        #expect(GapDistance.afterLongGap(straight: 60, duration: 1800) == 0)      // Zittern in der Hütte
        #expect(GapDistance.afterLongGap(straight: 20_000, duration: 140) == 0)
    }

    @Test func engineBridgesALongGap() {
        var engine = TrackingEngine()
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000), start = GeoPoint(latitude: 46.98, longitude: 10.32)
        func fix(_ s: Double, _ meters: Double) -> SensorEvent {
            .location(LocationReading(timestamp: t0 + s, coordinate: GeoMath.destination(from: start, bearing: 90, distance: meters),
                                      altitude: 2300, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 10, speedAccuracy: 0.5))
        }
        for s in 0...30 { engine.process(fix(Double(s), Double(s) * 10)) }
        let before = engine.metrics.distance
        for s in 180...190 { engine.process(fix(Double(s), Double(s) * 10)) }   // 150 s ohne GPS
        #expect(abs(engine.metrics.distance - before - 1600) < 40)
        #expect(abs(engine.metrics.averageMovingSpeed - 10) < 0.2)   // der Schnitt springt nicht
    }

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

    /// Bei dauernd schlechtem Empfang zählt der grobe Ort, aber nur mit verlässlichem Tempo und nur, wenn kein besserer kommt.
    @Test func coarseFixesCountOnlyWhenNothingBetterCame() {
        var f = LocationFilter()
        let tuning = TrackingTuning.standard
        #expect(f.accept(fix(0, speed: 10), tuning: tuning) == nil)
        #expect(f.accept(fix(1, north: 10, acc: 40, speed: 10), tuning: tuning) == .accuracy)
        #expect(f.accept(fix(4, north: 40, acc: 40), tuning: tuning) == .accuracy)              // WLAN-Ort ohne Tempo
        #expect(f.accept(fix(5, north: 50, acc: 80, speed: 10), tuning: tuning) == .accuracy)   // zu grob
        #expect(f.accept(fix(6, north: 60, acc: 40, speed: 10), tuning: tuning) == nil)
        #expect(f.accept(fix(7, north: 70, acc: 40, speed: 10), tuning: tuning) == .accuracy)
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
