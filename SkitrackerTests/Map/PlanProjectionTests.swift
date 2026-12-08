import Foundation
import Testing
@testable import Skitracker

/// Standort auf dem Pistenplan (Passpunkte + Thin-Plate-Spline).
struct PlanProjectionTests {
    static let reference = ResortLoader().planGeoreference("ischgl")

    @Test func controlPointsAreHitExactly() throws {
        let ref = try #require(Self.reference)
        let projection = try #require(PlanProjection(georeference: ref))
        #expect(ref.points.count >= 30)
        for p in ref.points {
            let image = projection.imagePoint(GeoPoint(latitude: p.lat, longitude: p.lon))
            #expect(abs(image.x - p.x) < 0.5 && abs(image.y - p.y) < 0.5, "\(p.name)")
        }
    }

    /// Je einen Passpunkt weglassen und vorhersagen: so genau ist die Position zwischen den Stationen.
    @Test func leaveOneOutErrorIsSmall() throws {
        let ref = try #require(Self.reference)
        var errors: [Double] = []
        for i in ref.points.indices {
            var reduced = ref
            reduced.points.remove(at: i)
            let projection = try #require(PlanProjection(georeference: reduced))
            let p = ref.points[i]
            let image = projection.imagePoint(GeoPoint(latitude: p.lat, longitude: p.lon))
            errors.append(hypot(image.x - p.x, image.y - p.y))
        }
        errors.sort()
        print("Pistenplan LOO-Fehler (px): Median \(errors[errors.count / 2]), max \(errors.last!)")
        #expect(errors[errors.count / 2] < 60)   // ~1 % der Bildbreite (5000 px)
    }

    @Test func headingPointsTowardTarget() throws {
        let ref = try #require(Self.reference)
        let projection = try #require(PlanProjection(georeference: ref))
        // Von der Idalp (A1 Berg) Richtung Greitspitze (O1 Berg): Auf dem Plan liegt die Greitspitze
        // fast genau darüber (Bild-y kleiner), leicht links.
        let idalp = GeoPoint(latitude: 46.98248, longitude: 10.31695)
        let greitspitze = GeoPoint(latitude: 46.97014, longitude: 10.33422)
        let bearing = GeoMath.bearing(from: idalp, to: greitspitze)
        let angle = projection.imageAngle(heading: bearing, at: idalp, step: 300)
        #expect(angle > 320 || angle < 10, "Winkel \(angle)")
        // Nord zeigt im Plan nach unten (Blick von Nordosten nach Südwesten).
        let north = projection.imageAngle(heading: 0, at: idalp)
        #expect(north > 120 && north < 240, "Nord \(north)")
    }

    @Test func coversOnlyTheResort() throws {
        let projection = try #require(Self.reference.flatMap(PlanProjection.init(georeference:)))
        #expect(projection.covers(GeoPoint(latitude: 46.98, longitude: 10.32)))
        #expect(!projection.covers(GeoPoint(latitude: 48.14, longitude: 11.58)))   // München
    }
}
