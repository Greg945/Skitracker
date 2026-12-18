import Foundation
import Testing
@testable import Skitracker

struct GeoMathTests {
    @Test func oneDegreeOfLatitudeIsAbout111Kilometers() {
        let d = GeoMath.distance(GeoPoint(latitude: 47, longitude: 10), GeoPoint(latitude: 48, longitude: 10))
        #expect(abs(d - 111_195) < 100)
    }

    @Test func distanceIsSymmetricAndZeroForSamePoint() {
        let a = GeoPoint(latitude: 47.0118, longitude: 10.2925)
        let b = GeoPoint(latitude: 46.9849, longitude: 10.3104)
        #expect(GeoMath.distance(a, a) == 0)
        #expect(abs(GeoMath.distance(a, b) - GeoMath.distance(b, a)) < 1e-6)
    }

    @Test(arguments: [
        (GeoPoint(latitude: 47.01, longitude: 10.29), 0.0),     // Nord
        (GeoPoint(latitude: 47.00, longitude: 10.30), 90.0),    // Ost
        (GeoPoint(latitude: 46.99, longitude: 10.29), 180.0),   // Süd
        (GeoPoint(latitude: 47.00, longitude: 10.28), 270.0),   // West
    ])
    func bearingPointsInTheRightDirection(target: GeoPoint, expected: Double) {
        let origin = GeoPoint(latitude: 47.00, longitude: 10.29)
        #expect(abs(GeoMath.bearing(from: origin, to: target) - expected) < 0.5)
    }

    @Test func polylineLengthIsSumOfSegments() {
        let pts = [GeoPoint(latitude: 47, longitude: 10), GeoPoint(latitude: 47.001, longitude: 10),
                   GeoPoint(latitude: 47.002, longitude: 10)]
        let expected = GeoMath.distance(pts[0], pts[1]) + GeoMath.distance(pts[1], pts[2])
        #expect(abs(GeoMath.length(of: pts) - expected) < 1e-6)
        #expect(GeoMath.length(of: [pts[0]]) == 0)
    }

    @Test func localProjectionRoundTrips() {
        let origin = GeoPoint(latitude: 46.98, longitude: 10.31)
        let projection = LocalProjection(origin: origin)
        let p = GeoPoint(latitude: 46.9912, longitude: 10.2987)
        let xy = projection.project(p)
        let back = projection.unproject(east: xy.east, north: xy.north)
        #expect(abs(back.latitude - p.latitude) < 1e-9)
        #expect(abs(back.longitude - p.longitude) < 1e-9)
        // Projektion stimmt auf kurze Distanz mit Haversine überein (< 0,2 %)
        let planar = (xy.east * xy.east + xy.north * xy.north).squareRoot()
        #expect(abs(planar - GeoMath.distance(origin, p)) / planar < 0.002)
    }
}
