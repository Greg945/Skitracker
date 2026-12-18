import Foundation
import Testing
@testable import Skitracker

/// Antippen auf der Karte: welcher Lift bzw. welche Piste getroffen wird (echtes Ischgl-Paket).
@MainActor
struct ElementPickerTests {
    private func resort() throws -> Resort { try ResortLoader().load("ischgl") }

    private func midpoint(_ line: [GeoPoint]) -> GeoPoint {
        let a = line[line.count / 2 - 1], b = line[line.count / 2]
        return GeoPoint(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
    }

    @Test func tapOnLiftPicksThatLift() throws {
        let r = try resort()
        let lift = try #require(r.lifts.first { $0.name == "Idjochbahn" })
        let picked = ElementPicker(resort: r).pick(at: midpoint(lift.line), radius: 30)
        #expect(picked == .lift(lift))
    }

    @Test func tapOnPistePicksAPisteOfThatGroup() throws {
        let r = try resort()
        let picker = ElementPicker(resort: r)
        // Jede längere Piste, die fern von Liften liegt, muss sich antippen lassen.
        let liftIndex = SpatialIndex(lines: r.lifts.map(\.line), cellSize: 100)
        let candidates = r.pistes.filter { !$0.isArea && $0.line.count >= 4 && $0.length > 300 }
            .filter { liftIndex.query(midpoint($0.line), radius: 60).isEmpty }
        #expect(candidates.count > 20)
        for piste in candidates.prefix(40) {
            guard case .piste(let hit)? = picker.pick(at: midpoint(piste.line), radius: 15) else {
                Issue.record("Keine Piste bei \(piste.title)"); continue
            }
            // Liegen zwei Pisten übereinander, ist jede richtig, die genau durch die Stelle läuft.
            let onSpot = !SpatialIndex(lines: [hit.line], cellSize: 100).query(midpoint(piste.line), radius: 1).isEmpty
            #expect(hit.id == piste.id || onSpot, "\(piste.title) → \(hit.title)")
        }
    }

    @Test func tapFarAwayPicksNothing() throws {
        let r = try resort()
        let nowhere = GeoPoint(latitude: 47.2, longitude: 10.9)   // weit außerhalb
        #expect(ElementPicker(resort: r).pick(at: nowhere, radius: 50) == nil)
    }
}
