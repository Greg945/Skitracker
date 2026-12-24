import Foundation
import Testing
@testable import Skitracker

/// Sprünge auf der Karte: in einer Abfahrt nur ihre eigenen, sonst alle des Tages.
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
        let t = track(jumpsAt: [3, 12, 18], highlight: 0...15)
        let expected = [t.points[3].coordinate, t.points[12].coordinate]
        #expect(t.parts().jumps.map(\.coordinate) == expected)
    }

    @Test func wholeDayShowsAllJumps() {
        var t = track(jumpsAt: [3, 19], highlight: 0...19)
        t.heatmap = false
        t.highlight = nil
        #expect(t.parts().jumps.map(\.airtime) == [0.6, 0.6])
    }

    /// Der Punkt nach dem Ende trägt die Flugzeit der letzten Sekunde: gehört noch zur Abfahrt, auf der Karte und in der Liste.
    @Test func landingAtTheEndBelongsToTheRun() {
        let t = track(jumpsAt: [16, 18], highlight: 0...15)
        #expect(t.parts().jumps.count == 1)
        let run = Segment(kind: .run, start: t.points[0].timestamp, end: t.points[15].timestamp, startIndex: 0, endIndex: 15)
        #expect(MotionTechnique.analyze(run, in: t.points)?.jumps.map(\.index) == [16])
        let outside = Segment(kind: .run, start: t.points[0].timestamp, end: t.points[15].timestamp, startIndex: 0, endIndex: 20)
        #expect(MotionTechnique.analyze(outside, in: t.points) == nil)
    }

    /// Die fusionierte Bahn hat keine Bewegungsdaten: Die Sprünge kommen aus der Auswertung und liegen auf der Bahn.
    @Test func fusedTrackShowsJumps() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let samples = (0..<500).map { i in
            FusedRun.Sample(t: Double(i) * 0.04, east: Double(i), north: 0, up: 0, vEast: 12, vNorth: 0, vUp: 0,
                            attitude: .identity, sigmaEast: 1, sigmaNorth: 1, sigmaUp: 1, bodySpeed: 12)
        }
        let run = FusedRun(startDate: start, frame: LocalFrame(latitude: 47, longitude: 10.3, altitude: 2000), samples: samples, quality: .init())
        let jump = MotionTechnique.Jump(index: 3, time: start.addingTimeInterval(10), airtime: 0.7, height: 0.6, distance: 8)
        let mark = try #require(MapTrack.fused(run, lean: nil, coloring: .speed, jumps: [jump]).parts().jumps.first)
        #expect(mark.airtime == 0.7)
        let expected = run.coordinate(of: samples[250])
        #expect(GeoMath.distance(mark.coordinate, GeoPoint(latitude: expected.latitude, longitude: expected.longitude)) < 5)
        #expect(MapTrack.fused(run, lean: nil, coloring: .speed) != MapTrack.fused(run, lean: nil, coloring: .speed, jumps: [jump]))
    }
}
