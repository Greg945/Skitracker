import Foundation
import Testing
@testable import Skitracker

struct DayJumpsTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func points(jumps: [Int: Double], motion: Bool = true) -> [TrackPoint] {
        (0..<60).map { i in
            TrackPoint(timestamp: t0 + Double(i), coordinate: GeoPoint(latitude: 47, longitude: 10.3 + Double(i) * 1e-4),
                       altitude: 2000 - Double(i), speed: 10, horizontalAccuracy: 5,
                       motion: motion ? PointMotion(maxG: 2, airtime: jumps[i] ?? 0) : nil)
        }
    }

    private func run(_ range: ClosedRange<Int>) -> Segment {
        Segment(kind: .run, start: t0 + Double(range.lowerBound), end: t0 + Double(range.upperBound), startIndex: range.lowerBound, endIndex: range.upperBound)
    }

    @Test func listsJumpsWithTheirRun() {
        // 35 liegt zwischen den Abfahrten (Lift) und zählt nicht
        let jumps = DayJumps(runs: [run(0...25), run(40...55)], points: points(jumps: [5: 0.4, 20: 0.7, 35: 0.9, 45: 0.5, 50: 0.7]))
        #expect(jumps.entries.map(\.run) == [0, 0, 1, 1])
        #expect(jumps.longest(3).map(\.jump.index) == [20, 50, 45])
        #expect(abs(jumps.totalAirtime - 2.3) < 1e-9)
    }

    @Test func landingBetweenTwoRunsCountsOnce() {
        let jumps = DayJumps(runs: [run(0...25), run(26...50)], points: points(jumps: [26: 0.5]))
        #expect(jumps.entries.count == 1)
    }

    @Test func nothingWithoutSensorsOrRuns() {
        #expect(DayJumps(runs: [run(0...25)], points: points(jumps: [5: 0.4], motion: false)).isEmpty)
        #expect(DayJumps(runs: [], points: points(jumps: [5: 0.4])).isEmpty)
    }
}
