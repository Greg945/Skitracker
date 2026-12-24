import Foundation
import Testing
@testable import Skitracker

@MainActor
struct TopSpeedSlopeTests {
    private static let start = GeoPoint(latitude: 46.98, longitude: 10.32)

    /// Gleichmäßiges Gefälle nach Osten.
    private struct Plane: ElevationModel {
        var slope: Double
        func elevation(latitude: Double, longitude: Double) -> Double? {
            2500 - slope * GeoMath.distance(GeoPoint(latitude: latitude, longitude: TopSpeedSlopeTests.start.longitude), GeoPoint(latitude: latitude, longitude: longitude))
        }
    }

    private func run(speed: Double, count: Int = 21) -> (Segment, [TrackPoint]) {
        let points = (0..<count).map { i in
            TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: Double(i)),
                       coordinate: GeoMath.destination(from: Self.start, bearing: 90, distance: Double(i) * speed),
                       altitude: 2500, speed: speed, horizontalAccuracy: 5)
        }
        var segment = Segment(kind: .run, start: points[0].timestamp, end: points[count - 1].timestamp, startIndex: 0, endIndex: count - 1)
        segment.maxSpeed = speed
        return (segment, points)
    }

    @Test func fasterAlongTheSlope() throws {
        let (segment, points) = run(speed: 20)
        let slope = try #require(TopSpeedSlope(segment, points: points, terrain: Plane(slope: 0.4)))
        #expect(abs(slope.gradient - 40) < 1)
        #expect(abs(slope.speed / 20 - 1.077) < 0.003)
    }

    @Test func nothingWithoutAUsableSlope() {
        let (segment, points) = run(speed: 20)
        #expect(TopSpeedSlope(segment, points: points, terrain: Plane(slope: 1.5)) == nil)
        // Zu kurz, um ein Gefälle zu messen
        let (short, few) = run(speed: 2, count: 5)
        #expect(TopSpeedSlope(short, points: few, terrain: Plane(slope: 0.4)) == nil)
        // Abschnitt passt nicht zu den Punkten
        #expect(TopSpeedSlope(segment, points: Array(points.prefix(5)), terrain: Plane(slope: 0.4)) == nil)
    }
}
