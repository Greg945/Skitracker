import Foundation
import Testing
@testable import Skitracker

@MainActor
struct DayReliefTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func segmentsBecomeUpAndDownOverTime() {
        let lift = Segment(kind: .lift, start: t0, end: t0 + 600, startIndex: 0, endIndex: 10,
                           startAltitude: 1400, endAltitude: 2300)
        let run = Segment(kind: .run, start: t0 + 600, end: t0 + 1200, startIndex: 10, endIndex: 20,
                          startAltitude: 2300, endAltitude: 1420)
        let samples = DayRelief.samples(segments: [lift, run])
        #expect(samples.count == 4)
        #expect(samples.first?.x == 0)
        #expect(samples.last?.x == 1)
        #expect(samples[1].altitude == 2300 && samples[1].kind == .lift)
        #expect(samples[3].altitude == 1420 && samples[3].kind == .run)
        #expect(samples.map(\.x) == samples.map(\.x).sorted())
    }

    @Test func emptyDayHasNoRelief() {
        #expect(DayRelief.samples(segments: []).isEmpty)
        #expect(DayRelief.samples(points: [], segments: []).isEmpty)
    }
}
