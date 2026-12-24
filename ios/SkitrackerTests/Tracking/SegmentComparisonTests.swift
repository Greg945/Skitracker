import Foundation
import Testing
@testable import Skitracker

@MainActor
struct SegmentComparisonTests {
    private func segment(_ kind: SegmentKind, _ from: Double, _ to: Double) -> Segment {
        Segment(kind: kind, start: Date(timeIntervalSinceReferenceDate: from), end: Date(timeIntervalSinceReferenceDate: to), startIndex: 0, endIndex: 1)
    }

    @Test func sameRidesAreNoChange() {
        let old = [segment(.lift, 0, 300), segment(.pause, 300, 400), segment(.run, 400, 700)]
        #expect(SegmentComparison(from: old, to: old).changes.isEmpty)
        // Etwas andere Grenzen und eine andere Pause zählen nicht
        let new = [segment(.lift, 10, 320), segment(.queue, 320, 390), segment(.run, 390, 690)]
        #expect(SegmentComparison(from: old, to: new).changes.isEmpty)
    }

    @Test func splitRunIsOneLessAndTwoMore() {
        let new = [segment(.run, 0, 290), segment(.pause, 290, 310), segment(.run, 310, 600)]
        let kinds = SegmentComparison(from: [segment(.run, 0, 600)], to: new).changes.map(\.kind)
        #expect(kinds.count { $0 == .removed } == 1)
        #expect(kinds.count { $0 == .added } == 2)
    }

    @Test func otherKindIsAChange() {
        let changes = SegmentComparison(from: [segment(.run, 0, 300)], to: [segment(.lift, 0, 300)]).changes
        #expect(changes.count == 2)
        #expect(Set(changes.map(\.id)).count == 2)
    }
}
