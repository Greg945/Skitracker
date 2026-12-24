import Foundation
import Testing
@testable import Skitracker

@MainActor
struct MapHighlightTests {
    /// Antippen eines Teilstücks hebt die ganze Piste hervor, nicht nur dieses Stück.
    @Test func highlightsEveryStrandOfThePiste() throws {
        let resort = try ResortLoader().load("ischgl")
        let ways = resort.pistes.filter { $0.groupKey == "piste:13" && !$0.isArea }
        #expect(ways.count > 1)
        let first = MapHighlight(.piste(try #require(ways.first)), resort: resort)
        #expect(first.lines.count == ways.count)
        #expect(first.id == "piste:13")
        // Ein anderes Stück derselben Piste ist dieselbe Markierung: Die Karte bewegt sich dann nicht noch einmal.
        #expect(MapHighlight(.piste(try #require(ways.last)), resort: resort).id == first.id)

        let lift = try #require(resort.lift(forGroup: "lift:A1"))
        let highlight = MapHighlight(.lift(lift), resort: resort)
        #expect(highlight.difficulty == nil)
        #expect(!highlight.lines.isEmpty)
    }
}
