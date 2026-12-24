import Foundation
import Testing
@testable import Skitracker

/// „Auf welcher Piste bin ich gerade?“ entlang einer echten Piste.
@MainActor
struct CurrentPisteTests {
    private func setup() throws -> (MapMatcher, [TrackPoint]) {
        let resort = try ResortLoader().load("ischgl")
        let piste = try #require(resort.pistes.filter { $0.groupKey == "piste:40" && !$0.isArea }.max { $0.length < $1.length })
        let line = SkiNetwork.densify(piste.line, elevations: nil, step: 10).map(\.0).prefix(80)
        let points = line.enumerated().map { i, p in
            TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: Double(i)), coordinate: p, altitude: 2500, speed: 10, horizontalAccuracy: 5)
        }
        return (MapMatcher.livePistes(of: resort), points)
    }

    private func segment(_ kind: SegmentKind, _ range: ClosedRange<Int>) -> Segment {
        Segment(kind: kind, start: Date(timeIntervalSinceReferenceDate: Double(range.lowerBound)),
                end: Date(timeIntervalSinceReferenceDate: Double(range.upperBound)), startIndex: range.lowerBound, endIndex: range.upperBound)
    }

    @Test func knowsThePisteDuringAndAfterTheRun() throws {
        let (matcher, points) = try setup()
        let last = points.count - 1
        #expect(matcher.currentPiste(points, segments: [segment(.run, 0...last)]) == "piste:40")
        #expect(matcher.currentPiste(points, segments: [segment(.run, 0...last - 10), segment(.pause, last - 9...last)]) == "piste:40")
    }

    @Test func saysNothingInTheLiftOrTooEarly() throws {
        let (matcher, points) = try setup()
        let last = points.count - 1
        #expect(matcher.currentPiste(points, segments: [segment(.run, 0...last - 10), segment(.lift, last - 9...last)]) == nil)
        #expect(matcher.currentPiste(points, segments: [segment(.run, 0...5)]) == nil)
        #expect(matcher.currentPiste(points, segments: []) == nil)
        // Abschnitte, die nicht zu den Punkten passen
        #expect(matcher.currentPiste(Array(points.prefix(20)), segments: [segment(.run, 0...last)]) == nil)
    }
}
