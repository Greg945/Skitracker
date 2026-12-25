import Foundation
import Testing
@testable import Skitracker

struct GoalSearchTests {
    private let titles = ["Piste 21", "Piste 1", "Piste 1a", "11 Höllenkar", "B2 Flimjochbahn", "Alp Trida", "A1 Silvrettabahn"]

    private func search(_ query: String) -> [String] { GoalSearch.matches(titles, query: query) { $0 } }

    @Test func exactNumberComesFirst() {
        #expect(search("1") == ["Piste 1", "Piste 1a", "11 Höllenkar", "Piste 21", "A1 Silvrettabahn"])
    }

    @Test func ignoresCaseUmlautsAndSpaces() {
        #expect(search(" hollen ") == ["11 Höllenkar"])
        #expect(search("b2") == ["B2 Flimjochbahn"])
        #expect(search("joch") == ["B2 Flimjochbahn"])
    }

    @Test func emptyQueryKeepsEverythingAndNonsenseNothing() {
        #expect(search("") == titles)
        #expect(search("xyz").isEmpty)
    }

    @MainActor
    @Test func recentGoalsAreRememberedNewestFirst() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let service = NavigationService(defaults: defaults)
        #expect(service.recentGoals.isEmpty)
        for goal in [NavigationService.Goal.group("lift:A1"), .group("piste:11"), .tour(["piste:1"]), .group("lift:A1")] { service.remember(goal) }
        #expect(service.recentGoals == ["lift:A1", "piste:11"])
        for i in 0..<20 { service.remember(.group("piste:\(i)")) }
        #expect(service.recentGoals.count == NavigationService.recentLimit)
        #expect(NavigationService(defaults: defaults).recentGoals.first == "piste:19")
    }
}
