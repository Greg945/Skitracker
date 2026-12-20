import Foundation
import Testing
@testable import Skitracker

/// Navigation auf der Piste, Pisten-Fortschritt und Crew (Version 3.0).
@MainActor
struct RoutingAndCrewTests {
    private func resort() throws -> Resort { try ResortLoader().load("ischgl") }

    // MARK: Navigation

    @Test func networkConnectsVillageToGreitspitzWithBluePistesOnly() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        #expect(net.nodes.count > 1000)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A2" }?.line.first)
        let hops = try #require(net.route(from: start, to: net.goalNodes(forGroup: "lift:B4"), ability: .easy))
        let route = SkiRoute(hops: hops, resort: resort, goalTitle: "B4")
        #expect(route.liftCount >= 1)
        // Nur blau: keine rote oder schwarze Piste unterwegs
        for step in route.steps {
            if case .piste(let d) = step.kind { #expect(SkiNetwork.Ability.easy.allows(d), "\(step.title)") }
        }
        #expect(route.distance > 1000)
        #expect(route.time > 300)
    }

    @Test func pistesAreOnlySkiedDownhill() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        // Vom Gipfel (Bergstation Greitspitzlift) ins Tal (Talstation Pardatschgratbahn) geht es ohne Lift nicht bergauf zurück:
        let top = try #require(resort.lifts.first { $0.groupKey == "lift:A2" }?.line.last)
        let hops = try #require(net.route(from: top, to: net.goalNodes(forGroup: "lift:A2"), ability: .expert))
        let route = SkiRoute(hops: hops, resort: resort, goalTitle: "A2")
        #expect(route.liftCount == 0, "Talstation von oben ist ohne Lift erreichbar")
    }

    @Test func progressAlongRouteAndOffRoute() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A2" }?.line.first)
        let hops = try #require(net.route(from: start, to: net.goalNodes(forGroup: "lift:B4"), ability: .intermediate))
        let route = SkiRoute(hops: hops, resort: resort, goalTitle: "B4")
        let mid = route.line[route.line.count / 2]
        let p = route.progress(at: mid)
        #expect(p.offRoute < 1)
        #expect(p.along > 0 && p.remaining > 0)
        let far = GeoMath.destination(from: mid, bearing: 90, distance: 300)
        #expect(route.progress(at: far).offRoute > NavigationService.offRouteLimit)
        #expect(route.progress(at: route.line.last!).arrived)
    }

    // MARK: Fortschritt

    @Test func milestoneAndLevelsForEmptySeason() throws {
        let resort = try resort()
        let c = PisteCollection(resort: resort, records: RecordBook(days: []))
        #expect(c.levels.map(\.total).reduce(0, +) == c.items.filter { $0.level != nil }.count)
        let next = try #require(c.nextMilestone)
        #expect(next.target == 0.1)
        #expect(next.missing == Int((0.1 * Double(c.items.count)).rounded(.up)))
        let here = try #require(resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last)
        let nearest = try #require(c.nearestUndriven(to: here, resort: resort))
        #expect(nearest.distance < 1500)
    }

    // MARK: Crew

    @Test func crewCardRoundTripAndHeadToHead() throws {
        var me = CrewCard(name: "Greg", color: "#FF7A1A", resortID: "ischgl")
        me.descent = 12_000; me.topSpeed = 20; me.runs = 30; me.pistes = ["piste:1", "piste:2"]; me.pisteTotal = 10
        // ISO-8601 speichert ganze Sekunden
        var friend = CrewCard(name: "Alex", color: "#7A5CFF", updated: Date(timeIntervalSince1970: 1_800_000_000), resortID: "ischgl")
        friend.descent = 9_000; friend.topSpeed = 22; friend.runs = 30; friend.pistes = ["piste:1", "piste:2", "piste:3"]; friend.pisteTotal = 10
        let decoded = try CrewCard.decode(friend.encoded())
        #expect(decoded == friend)
        let h2h = HeadToHead(me: me, friend: friend)
        #expect(h2h.myScore == 1)       // Höhenmeter
        #expect(h2h.theirScore == 2)    // Pisten, Tempo; Abfahrten gleich
        #expect(CrewRanking.ahead(of: me, in: [friend]).map(\.name) == ["Alex"])
        #expect(CrewRanking.ranked([me, friend], by: .descent).first?.name == "Greg")
    }

    @Test func crewCardDecodesToleratesMissingFields() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Sam"}"#
        let card = try CrewCard.decode(Data(json.utf8))
        #expect(card.name == "Sam")
        #expect(card.pistes.isEmpty && card.completion == 0)
    }

    @Test func demoFriendLoopsOverRealPistesAndLifts() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        let alex = DemoFriend(network: net, resort: resort)
        #expect(!alex.isEmpty)
        #expect(alex.cycle > 20 * 60)
        #expect(alex.pisteKeys.count >= 3)
        var sawLift = false, sawPiste = false
        for k in 0..<40 {
            let p = try #require(alex.position(at: Date(timeIntervalSinceReferenceDate: Double(k) * 120)))
            #expect(resort.manifest.contains(p.point))
            if p.onLift { sawLift = true } else { sawPiste = true }
        }
        #expect(sawLift && sawPiste)
        // Gleiche Zeit = gleicher Ort
        let t = Date(timeIntervalSinceReferenceDate: 1_000)
        #expect(alex.position(at: t) == alex.position(at: t))
    }
}
