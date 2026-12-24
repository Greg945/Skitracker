import Foundation
import Testing
@testable import Skitracker

/// Welche Pisten an einer Bergstation losgehen, an den echten Daten von Ischgl.
@MainActor
struct LiftExitsTests {
    private func exits() throws -> (Resort, LiftExits) {
        let resort = try ResortLoader().load("ischgl")
        return (resort, LiftExits(resort: resort, network: SkiNetwork(resort: resort)))
    }

    @Test func greitspitzHasItsPistes() throws {
        let (_, exits) = try exits()
        let refs = Set(exits[lift: "lift:B4"].map(\.ref))
        #expect(refs.isSuperset(of: ["13", "14", "14a", "70", "72"]))
        // Beginnt weit weg auf der anderen Seite des Gebiets
        #expect(!refs.contains("40"))
    }

    @Test func nearestFirstWithinTheLimit() throws {
        let (resort, exits) = try exits()
        for key in Set(resort.lifts.map(\.groupKey)) {
            let distances = exits[lift: key].map(\.distance)
            #expect(distances == distances.sorted())
            #expect(distances.allSatisfy { $0 <= LiftExits.Tuning.standard.maxDistance })
        }
        #expect(exits[lift: "lift:gibt es nicht"].isEmpty)
    }

    /// Beide Richtungen sagen dasselbe.
    @Test func pisteKnowsItsLifts() throws {
        let (_, exits) = try exits()
        let lifts = exits.lifts(toPiste: "piste:40")
        #expect(lifts.contains("lift:D1") && lifts.contains("lift:E4"))
        for lift in lifts { #expect(exits[lift: lift].contains { $0.key == "piste:40" }) }
        // Liegt weiter unten, kein Lift führt direkt hin
        #expect(exits.lifts(toPiste: "piste:39").isEmpty)
    }
}
