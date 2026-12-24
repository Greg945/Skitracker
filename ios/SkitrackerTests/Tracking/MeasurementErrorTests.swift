import Foundation
import Testing
@testable import Skitracker

/// Messfehler, die Höhe oder Tempo eines ganzen Tages verfälschen (Gegenstück zu `MeasurementErrorsTest.kt`).
@MainActor
struct MeasurementErrorTests {
    private static let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Lift 600 s (+500 m), Abfahrt 400 s (−500 m), wiederholt.
    private static func profile(_ t: Double) -> Double {
        let c = t.truncatingRemainder(dividingBy: 1000)
        return c < 600 ? 2000 + 500 * c / 600 : 2500 - 500 * (c - 600) / 400
    }

    /// 1 Hz GPS mit Rauschen 0,8 · `accuracy`; Barometer relativ zur Höhe `barometerZero` (nil = keins).
    private static func events(_ from: Int, _ to: Int, accuracy: Double, reported: Double?,
                               barometerZero: Double? = nil) -> [SensorEvent] {
        var noise = VerticalEstimatorTests.Noise(state: 1)
        var out: [SensorEvent] = []
        for i in from...to {
            let t = Double(i)
            if let zero = barometerZero {
                out.append(.altitude(AltitudeReading(timestamp: t0 + t, relativeAltitude: profile(t) - zero + 0.1 * noise.gauss(),
                                                     pressure: nil)))
            }
            out.append(.location(LocationReading(
                timestamp: t0 + t + 0.5, coordinate: GeoPoint(latitude: 47 + t * 3e-5, longitude: 10.3),
                altitude: profile(t + 0.5) + 0.8 * accuracy * noise.gauss(), horizontalAccuracy: 5,
                verticalAccuracy: reported, speed: 5, speedAccuracy: 0.5)))
        }
        return out
    }

    private static func worstError(_ engine: inout TrackingEngine, _ events: [SensorEvent], skip: Double = 0) -> Double {
        var worst = 0.0
        for e in events {
            engine.process(e)
            guard e.timestamp.timeIntervalSince(events[0].timestamp) >= skip else { continue }
            worst = max(worst, abs((engine.metrics.currentAltitude ?? 0) - profile(e.timestamp.timeIntervalSince(t0))))
        }
        return worst
    }

    // MARK: Ungenaue GPS-Höhe ohne Barometer

    @Test(arguments: [(8.5, 8.5), (12, 12), (20, 20), (12, nil)] as [(Double, Double?)])
    func poorVerticalAccuracyStillCountsElevation(accuracy: Double, reported: Double?) throws {
        var engine = TrackingEngine()
        for e in Self.events(0, 4000, accuracy: accuracy, reported: reported) { engine.process(e) }
        let day = DayAnalyzer().analyze(engine.drainPoints())
        #expect(abs(engine.metrics.ascent - 2000) < 300)
        #expect(abs(engine.metrics.descent - 2000) < 300)
        #expect(abs(try #require(day.correctedElevation).descent - 2000) < 200)
        #expect(day.segments.count { $0.kind == .lift } == 4)
        #expect(day.segments.count { $0.kind == .run } == 4)
    }

    @Test func altitudeDoesNotFreezeWhenAccuracyGetsWorse() {
        var engine = TrackingEngine()
        for e in Self.events(0, 300, accuracy: 5, reported: 5) { engine.process(e) }
        #expect(Self.worstError(&engine, Self.events(301, 4000, accuracy: 9, reported: 9)) < 40)
    }

    // MARK: Neustart der App während der Aufnahme

    @Test(arguments: [5, 60, 400])
    func restartDuringTheDayDoesNotCountTheBarometerReset(gap: Int) throws {
        var before = TrackingEngine()
        for e in Self.events(0, 1550, accuracy: 5, reported: 5, barometerZero: 2000) { before.process(e) }
        var engine = try JSONDecoder().decode(TrackingEngine.self, from: JSONEncoder().encode(before))
        engine.barometerRestarted()
        let restart = 1550 + gap
        let later = Self.events(restart, 4000, accuracy: 5, reported: 5, barometerZero: Self.profile(Double(restart)))
        #expect(Self.worstError(&engine, later, skip: 15) < 15)
        var up = 0.0, down = 0.0
        for t in restart..<4000 {
            let d = Self.profile(Double(t + 1)) - Self.profile(Double(t))
            if d > 0 { up += d } else { down -= d }
        }
        #expect(abs(engine.metrics.ascent - before.metrics.ascent - up) < 40)
        #expect(abs(engine.metrics.descent - before.metrics.descent - down) < 40)
        #expect((2485...2515).contains(engine.metrics.maxAltitude ?? 0))
        #expect((1985...2015).contains(engine.metrics.minAltitude ?? 0))
    }

    // MARK: Höchster Punkt

    @Test(arguments: [nil, 2000] as [Double?], [5.0, 30.0])
    func badFirstFixDoesNotSetTheHighestPoint(barometerZero: Double?, reported: Double) {
        var engine = TrackingEngine()
        for (i, e) in Self.events(0, 3000, accuracy: 5, reported: 5, barometerZero: barometerZero).enumerated() {
            if i < 2, case .location(var r) = e {
                r.altitude = 2620
                r.verticalAccuracy = reported
                engine.process(.location(r))
            } else {
                engine.process(e)
            }
        }
        #expect((2485...2515).contains(engine.metrics.maxAltitude ?? 0))
        #expect((1980...2015).contains(engine.metrics.minAltitude ?? 0))
    }

    // MARK: Tempo ohne verlässliches Doppler-Signal

    private static func ride(noise meters: Double, speedAccuracy: (Int) -> Double?) -> TrackingEngine {
        var noise = VerticalEstimatorTests.Noise(state: 5)
        var engine = TrackingEngine()
        for i in 0...3600 {
            let p = GeoPoint(latitude: 47 + (Double(i) * 10 + meters * noise.gauss()) / 111_195,
                             longitude: 10.3 + meters * noise.gauss() / 75_900)
            engine.process(.location(LocationReading(
                timestamp: t0 + Double(i), coordinate: p, altitude: 2000, horizontalAccuracy: 8, verticalAccuracy: 5,
                speed: 10 + 0.3 * noise.gauss(), speedAccuracy: speedAccuracy(i))))
        }
        return engine
    }

    @Test func positionNoiseDoesNotSetTopSpeed() throws {
        // jede zweite Minute ohne verlässliches Tempo
        var engine = Self.ride(noise: 6) { $0 / 60 % 2 == 0 ? 0.5 : 3 }
        let fastest = try #require(engine.drainPoints().dropFirst(10).map(\.speed).max())
        #expect((9.5...11).contains(engine.metrics.maxSpeed))
        #expect(fastest < 14)
        #expect(abs(engine.metrics.distance / 36_000 - 1) < 0.03)
    }

    @Test func phoneWithoutSpeedAccuracyStillHasTopSpeed() {
        let engine = Self.ride(noise: 3) { _ in nil }
        #expect((9...13).contains(engine.metrics.maxSpeed))
        #expect(abs(engine.metrics.distance / 36_000 - 1) < 0.03)
    }
}
