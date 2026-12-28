import Foundation
import Testing
@testable import Skitracker

/// Unmögliche Orte, Tempo- und Höhenwerte zählen nicht, normale GPS-Daten bleiben alle (Gegenstück zu `ImplausibleGpsTest.kt`).
@MainActor
struct ImplausibleGPSTests {
    private struct Day {
        var engine: TrackingEngine
        var points: [TrackPoint]
        var result: DayAnalyzer.Result
        var m: TrackingMetrics { engine.metrics }
        var descent: Double { result.correctedElevation?.descent ?? m.descent }
        var topSpeed: Double { result.segments.filter { $0.kind == .run }.map(\.maxSpeed).max() ?? 0 }
    }

    private static let files = ["ischgl_synthetic_day.skireplay", "ischgl_real_day.skireplay"]

    private func log(_ file: String) async throws -> ReplayLog {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        return try await ReplayParser.load(contentsOf: item.url)
    }

    private func day(_ log: ReplayLog, barometer: Bool, change: (SensorEvent) -> SensorEvent = { $0 }) -> Day {
        var tuning = TrackingTuning()
        tuning.vertical.usesBarometer = barometer
        var engine = TrackingEngine(tuning: tuning)
        for e in log.entries { engine.process(change(e.event)) }
        let points = engine.drainPoints()
        return Day(engine: engine, points: points, result: DayAnalyzer().analyze(points))
    }

    /// Mitte der zweiten Abfahrt der ungestörten Auswertung.
    private func middleOfRun(_ d: Day) throws -> Date {
        let runs = d.result.segments.filter { $0.kind == .run }
        let run = try #require(runs.dropFirst().first)
        return run.start.addingTimeInterval(run.end.timeIntervalSince(run.start) / 2)
    }

    private func locations(from: Date, duration: Double, change: @escaping (inout LocationReading) -> Void) -> (SensorEvent) -> SensorEvent {
        { e in
            let t = e.timestamp.timeIntervalSince(from)
            guard case .location(var r) = e, t >= 0, t < duration else { return e }
            change(&r)
            return .location(r)
        }
    }

    @Test func positionJumpsStayOffTheTrack() async throws {
        for file in Self.files {
            let log = try await log(file)
            let clean = day(log, barometer: false)
            let at = try middleOfRun(clean)
            for (distance, duration) in [(300.0, 1.0), (3000, 10)] {
                let d = day(log, barometer: false, change: locations(from: at, duration: duration) {
                    $0.coordinate = GeoMath.destination(from: $0.coordinate, bearing: 90, distance: distance)
                })
                let truth = Dictionary(clean.points.map { ($0.timestamp, $0.coordinate) }, uniquingKeysWith: { a, _ in a })
                #expect(d.points.allSatisfy { p in truth[p.timestamp].map { GeoMath.distance($0, p.coordinate) < 1 } ?? true })
                #expect(abs(d.m.distance / clean.m.distance - 1) < 0.005)
            }
        }
    }

    @Test func wrongSpeedSetsNoRecord() async throws {
        for file in Self.files {
            let log = try await log(file)
            let clean = day(log, barometer: false)
            let at = try middleOfRun(clean)
            for speed in [70.0, 40] {
                let d = day(log, barometer: false, change: locations(from: at, duration: 8) { $0.speed = speed })
                #expect(abs(d.m.maxSpeed - clean.m.maxSpeed) < 0.3)
                #expect(abs(d.topSpeed - clean.topSpeed) < 0.3)
                #expect(d.engine.rejectedSpeedCount >= 4)
            }
        }
    }

    @Test func altitudeJumpsAddNoElevation() async throws {
        for file in Self.files {
            let log = try await log(file)
            for barometer in [true, false] {
                let clean = day(log, barometer: barometer)
                let at = try middleOfRun(clean)
                for duration in [5.0, 30, 90] {
                    let d = day(log, barometer: barometer, change: locations(from: at, duration: duration) { $0.altitude = $0.altitude.map { $0 + 200 } })
                    #expect(abs(d.m.descent - clean.m.descent) < 60, "\(file) \(barometer) \(duration): \(d.m.descent)")
                    #expect(abs(d.descent - clean.descent) < 20, "\(file) \(barometer) \(duration): \(d.descent)")
                }
            }
        }
    }

    @Test func barometerJumpsAddNoElevation() async throws {
        for file in Self.files {
            let log = try await log(file)
            let clean = day(log, barometer: true)
            let at = try middleOfRun(clean)
            for duration in [1.0, 30, 1e9] {
                let d = day(log, barometer: true) { e in
                    let t = e.timestamp.timeIntervalSince(at)
                    guard case .altitude(var r) = e, t >= 0, t < duration else { return e }
                    r.relativeAltitude += 60
                    return .altitude(r)
                }
                #expect(abs(d.m.ascent - clean.m.ascent) < 5)
                #expect(abs(d.m.descent - clean.m.descent) < 20)
            }
        }
    }

    @Test func jumpWithoutReturnStaysInTheDay() {
        let values = (0..<40).map { $0 < 20 ? 2000.0 : 2200 }
        #expect(VerticalReanalysis.withoutJumps(values, times: (0..<40).map(Double.init), accuracies: [Double?](repeating: 5, count: 40), tuning: .standard) == values)
    }

    /// Schnelle, steile Fahrt mit bis zu 130 km/h, 14 m/s Sinken, Schwüngen und harten Bremsungen: Nichts fällt weg.
    @Test func fastSkiingIsKept() {
        for seed in 1...20 {
            var noise = VerticalEstimatorTests.Noise(state: UInt64(seed))
            var engine = TrackingEngine()
            var tuning = TrackingTuning()
            tuning.vertical.maxVerticalSpeed = 1e9
            var old = TrackingEngine(tuning: tuning)
            var p = GeoPoint(latitude: 46.98, longitude: 10.31)
            var altitude = 2800.0, v = 0.0, top = 0.0, east = 0.0, north = 0.0
            for i in 0..<240 {
                let phase = i % 60
                let next = phase < 8 ? v + 4.5 : phase < 40 ? 36 : phase < 43 ? max(0, v - 14) : v
                let mean = (v + next) / 2
                v = min(next, 36)
                top = max(top, v)
                p = GeoMath.destination(from: p, bearing: 180 + 50 * sin(Double(i) / 2), distance: mean)
                altitude -= mean * 0.39
                east = east * 0.95 + noise.gauss()
                north = north * 0.95 + noise.gauss()
                let seen = GeoMath.destination(from: GeoMath.destination(from: p, bearing: 0, distance: north), bearing: 90, distance: east)
                let fix = LocationReading(timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(i)), coordinate: seen,
                                          altitude: altitude + 3 * noise.gauss(), horizontalAccuracy: 5, verticalAccuracy: 5,
                                          speed: max(0, v + 0.3 * noise.gauss()), speedAccuracy: 0.5)
                engine.process(.location(fix))
                old.process(.location(fix))
            }
            #expect(engine.metrics.rejectedCount == 0)
            #expect(engine.rejectedSpeedCount == 0)
            #expect(abs(engine.metrics.maxSpeed - top) < 1)
            #expect(engine.metrics.descent == old.metrics.descent)
        }
    }
}
