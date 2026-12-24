import Foundation
import Testing
@testable import Skitracker

struct RunDuelTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Abfahrt nach Norden mit Schwüngen; Tempo je Stelle, bei `stopAt` steht man.
    private func run(length: Double = 1500, swing: Double = 0, from: Double = 0, stopAt: Double? = nil, stop: Int = 0,
                     speed: (Double) -> Double) -> ArraySlice<TrackPoint> {
        let projection = LocalProjection(origin: GeoPoint(latitude: 47, longitude: 10.3))
        var out: [TrackPoint] = [], north = from, t = t0, waited = false
        func add(_ v: Double) {
            out.append(TrackPoint(timestamp: t, coordinate: projection.unproject(east: swing * sin(north / 12), north: north),
                                  altitude: 2500 - north * 0.2, speed: v, horizontalAccuracy: 5))
            t += 1
        }
        while north <= length {
            if let s = stopAt, north >= s, !waited { waited = true; for _ in 0..<stop { add(0) } }
            let v = speed(north)
            add(v)
            north += v
        }
        return out[...]
    }

    @Test func constantSpeedsGiveTheExpectedGap() throws {
        let duel = try #require(RunDuel(run { _ in 10 }, against: run { _ in 15 }))
        #expect(abs(duel.gap - duel.length * (1 / 10.0 - 1 / 15.0)) < 2)
        #expect(duel.length > 1400)
    }

    @Test func findsTheSlowStretch() throws {
        let duel = try #require(RunDuel(run { (600..<800).contains($0) ? 5 : 12 }, against: run { _ in 12 }))
        let worst = try #require(duel.worst)
        #expect(abs(worst.from - 600) <= 75)
        #expect(abs(worst.change - 200 * (1 / 5.0 - 1 / 12.0)) < 4)
        #expect(duel.best == nil)
    }

    /// Weite Schwünge machen den Weg länger, aber die Stelle auf der Piste bleibt dieselbe.
    @Test func wideTurnsStayAligned() throws {
        let duel = try #require(RunDuel(run(swing: 12) { _ in 10 }, against: run { _ in 10 }))
        #expect(abs(duel.gap) < 5)
    }

    @Test func countsStandingAndLaterStart() throws {
        let duel = try #require(RunDuel(run(stopAt: 700, stop: 30) { _ in 12 }, against: run(from: 200) { _ in 12 }))
        #expect(abs(duel.stopped - 30) <= 2)
        #expect(duel.otherStopped == 0)
        #expect(abs(duel.gap - 30) < 3)
    }

    @Test func differentPlacesCannotBeCompared() {
        #expect(RunDuel(run { _ in 12 }, against: run(length: 6000, from: 5000) { _ in 12 }) == nil)
    }
}
