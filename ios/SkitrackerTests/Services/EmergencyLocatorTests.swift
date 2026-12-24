import Foundation
import Testing
@testable import Skitracker

struct EmergencyLocatorTests {
    private func resort() throws -> Resort { try ResortLoader().load("ischgl") }

    @Test func describesPisteAndStation() throws {
        let resort = try resort(), locator = EmergencyLocator(resort: resort)
        let piste = try #require(resort.pistes.first { !$0.isArea && $0.ref?.isEmpty == false && $0.line.count > 10 })
        #expect(locator.place(at: piste.line[piste.line.count / 2]).piste?.hasPrefix("Auf Piste") == true)
        let lift = try #require(resort.lifts.first { $0.line.count >= 2 })
        #expect(locator.place(at: lift.line[0]).station?.hasPrefix("Bei der ") == true)
        // Wien: nichts in der Nähe
        #expect(locator.place(at: GeoPoint(latitude: 48.2, longitude: 16.37)) == EmergencyLocator.Place())
    }

    @Test func responsiblePisteRescueComesFirst() throws {
        let resort = try resort(), locator = EmergencyLocator(resort: resort)
        let region = try #require(resort.manifest.regions?.first)
        let swiss = try #require(resort.lifts.first { region.contains($0) && $0.line.count >= 2 })
        #expect(locator.contacts(for: locator.place(at: swiss.line[0])).first?.region == region.id)
        #expect(locator.contacts(for: nil).first?.region == nil)
        for c in locator.contacts(for: nil) { #expect(c.url != nil) }
    }

    @Test func formatsCoordinates() {
        let p = GeoPoint(latitude: 46.98065, longitude: 10.31652)
        #expect(EmergencyLocator.decimal(p) == "46.98065, 10.31652")
        #expect(EmergencyLocator.degrees(p) == "46° 58′ 50,3″ N, 10° 18′ 59,5″ O")
        #expect(EmergencyLocator.direction(0) == "nördlich")
        #expect(EmergencyLocator.direction(350) == "nördlich")
        #expect(EmergencyLocator.direction(225) == "südwestlich")
    }
}
