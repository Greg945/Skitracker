import Foundation
import Testing
@testable import Skitracker

@MainActor
struct RouteTimetableTests {
    /// Von der Idalp zu einem Lift, für den man vorher einen anderen braucht.
    private func route() throws -> SkiRoute {
        let resort = try ResortLoader().load("ischgl")
        let net = SkiNetwork(resort: resort)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last)
        let hops = try #require(net.route(from: start, to: net.goalNodes(forGroup: "lift:D1"), ability: .expert))
        return SkiRoute(hops: hops, resort: resort, goalTitle: "D1")
    }

    @Test func arrivalIsNowPlusTheRemainingTime() throws {
        let route = try route()
        let noon: TimeInterval = 12 * 3600
        let full = RouteTimetable(route: route, now: noon, closing: [:])
        #expect(abs(full.arrival - noon - route.time) < 1)
        #expect(full.risk == nil)
        let half = RouteTimetable(route: route, along: route.distance / 2, now: noon, closing: [:])
        #expect(half.arrival < full.arrival && half.arrival > noon)
        #expect(abs(RouteTimetable(route: route, along: route.distance + 500, now: noon, closing: [:]).arrival - noon) < 1)
    }

    @Test func warnsAboutALiftThatClosesBefore() throws {
        let route = try route()
        let lift = try #require(route.steps.first { $0.kind == .lift })
        let key = try #require(lift.key)
        let before = route.steps.prefix { $0.index < lift.index }.reduce(0) { $0 + $1.time }
        let closing = [key: 16 * 60]
        let early = RouteTimetable(route: route, now: 12 * 3600, closing: closing)
        #expect(early.risk == nil)
        let late = RouteTimetable(route: route, now: 16 * 3600 + 60, closing: closing)
        #expect(late.risk?.key == key && late.risk?.isTooLate == true)
        let tight = RouteTimetable(route: route, now: 16 * 3600 - before - 120, closing: closing)
        #expect(tight.risk?.key == key && tight.risk?.isTooLate == false)
        // Mitten im Lift ist der Schluss egal, und „heute zu“ (0) regelt die Planung
        let onLift = RouteTimetable(route: route, along: lift.offset + lift.distance / 2, now: 16 * 3600 + 60, closing: closing)
        #expect(onLift.risk?.key != key)
        #expect(RouteTimetable(route: route, now: 16 * 3600 + 60, closing: [key: 0]).risk == nil)
    }

    /// Die Route endet an der Talstation des Ziellifts, auch der muss dann noch fahren.
    @Test func warnsWhenTheGoalLiftIsClosed() throws {
        let route = try route()
        let late = RouteTimetable(route: route, goalKey: "lift:D1", now: 16 * 3600, closing: ["lift:D1": 16 * 60])
        #expect(late.risk?.key == "lift:D1" && late.risk?.isTooLate == true)
        #expect(RouteTimetable(route: route, goalKey: "lift:D1", now: 12 * 3600, closing: ["lift:D1": 16 * 60]).risk == nil)
    }

    @Test func clockIsRounded() {
        #expect(RouteTimetable.clock(14 * 3600 + 7 * 60) == "14:05")
        #expect(RouteTimetable.clock(14 * 3600 + 58 * 60) == "15:00")
        #expect(RouteTimetable.clock(16 * 3600 + 15 * 60, exact: true) == "16:15")
    }
}
