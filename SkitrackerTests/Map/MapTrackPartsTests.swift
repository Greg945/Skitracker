import Foundation
import Testing
@testable import Skitracker

/// Sprünge erscheinen nur im hervorgehobenen (Heatmap-)Bereich der Karte.
struct MapTrackPartsTests {
    private func track(jumpsAt jumps: Set<Int>, highlight: ClosedRange<Int>) -> MapTrack {
        let points = (0..<20).map { i in
            TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(i)),
                       coordinate: GeoPoint(latitude: 47, longitude: 10.3 + Double(i) * 1e-4),
                       altitude: 2000 - Double(i), speed: 12, horizontalAccuracy: 5,
                       motion: PointMotion(yawRate: 0.2, airtime: jumps.contains(i) ? 0.6 : 0))
        }
        let run = Segment(kind: .run, start: points[0].timestamp, end: points[19].timestamp, startIndex: 0, endIndex: 19)
        return MapTrack(points: points, segments: [run], revision: 1, highlight: highlight, heatmap: true)
    }

    @Test func jumpsInsideHighlightOnly() {
        #expect(track(jumpsAt: [3, 12, 18], highlight: 0...15).parts().jumps == [3, 12])
    }

    @Test func noJumpsWithoutHeatmap() {
        var t = track(jumpsAt: [3], highlight: 0...19)
        t.heatmap = false
        #expect(t.parts().jumps.isEmpty)
    }
}
