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

    /// Ein Lift hat in der Route nur Anfang und Ende. Mitten auf der Fahrt ist man trotzdem auf der Route.
    @Test func ridingALiftIsOnTheRoute() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A2" }?.line.first)
        let hops = try #require(net.route(from: start, to: net.goalNodes(forGroup: "lift:B4"), ability: .intermediate))
        let route = SkiRoute(hops: hops, resort: resort, goalTitle: "B4")
        let lifts = route.steps.filter { $0.kind == .lift }
        #expect(!lifts.isEmpty)
        for step in lifts {
            let a = step.line[0], b = step.line[1]
            let middle = GeoPoint(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
            let p = route.progress(at: middle, hint: step.offset)
            #expect(p.offRoute < NavigationService.offRouteLimit)
            #expect(p.stepIndex == step.index)
        }
    }

    /// Runde über neue Pisten: jede einmal, in der Zeit, passend zum Können und ohne geschlossene.
    @Test func tourOverNewPistes() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last)
        let wanted = Set(PisteCollection(resort: resort, records: RecordBook(days: [])).items.map(\.key))
        let tour = try #require(PisteTour.plan(in: net, from: start, wanted: wanted, ability: .easy, maxTime: 3600))
        #expect(tour.keys.count >= 3)
        #expect(Set(tour.keys).count == tour.keys.count)
        #expect(tour.time <= 3600)
        #expect(zip(tour.hops, tour.hops.dropFirst()).allSatisfy { GeoMath.distance($0.to, $1.from) < 1 })
        for hop in tour.hops { if case .piste(_, let d) = hop.kind { #expect(SkiNetwork.Ability.easy.allows(d)) } }

        let first = try #require(tour.keys.first)
        let other = try #require(PisteTour.plan(in: net, from: start, wanted: wanted, ability: .easy, avoiding: [first], maxTime: 3600))
        #expect(!other.keys.contains(first))
        #expect(!other.hops.contains { $0.pisteKey == first })

        // Unterwegs: Gefahrenes fällt weg, der Rest behält die Reihenfolge
        let route = SkiRoute(hops: tour.hops, resort: resort, goalTitle: "")
        #expect(route.remaining(of: tour.keys, along: 0) == tour.keys)
        let left = route.remaining(of: tour.keys, along: route.distance * 0.6)
        #expect(!left.isEmpty && left.count < tour.keys.count)
        #expect(PisteTour.along(left, in: net, from: start, ability: .easy)?.keys == left)
        #expect(route.remaining(of: tour.keys, along: route.distance).isEmpty)
    }

    /// Kurz vor Betriebsschluss plant die Runde nichts mehr, von dem man nicht heimkommt.
    @Test func tourLeavesTimeForTheWayHome() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last)
        let wanted = Set(PisteCollection(resort: resort, records: RecordBook(days: [])).items.map(\.key))
        let closing = Dictionary(resort.lifts.map { ($0.groupKey, 16 * 60) }) { a, _ in a }
        let home = WayHome(network: net, resort: resort, base: .ischgl, closing: closing, ability: .intermediate)
        func tour(at hour: Double) -> PisteTour? {
            PisteTour.plan(in: net, from: start, wanted: wanted, ability: .intermediate, maxTime: 3 * 3600,
                           limits: .init(start: hour * 3600, closing: closing, home: home))
        }
        let morning = try #require(tour(at: 9)), late = tour(at: 15.5)
        #expect(morning.keys.count > (late?.keys.count ?? 0))
        #expect(tour(at: 19) == nil)
        if let late {
            let end = try #require(late.hops.last?.to)
            let latest = try #require(home.latestDeparture(from: end))
            #expect(15.5 * 3600 + late.time * 1.3 <= latest.latest + 60)
        }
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

    private func stats(winter: Int = 2026, runs: Int = 30, descent: Double, top: Double, pistes: Int) -> CrewStats {
        var s = CrewStats(winter: winter)
        (s.days, s.runs, s.descent, s.topSpeed, s.pistes, s.pisteTotal) = (5, runs, descent, top, pistes, 10)
        return s
    }

    @Test func headToHeadAndRanking() {
        let mine = stats(descent: 12_000, top: 20, pistes: 2), theirs = stats(descent: 9_000, top: 22, pistes: 3)
        let h2h = HeadToHead(me: mine, friend: theirs)
        #expect(h2h.myScore == 1)       // Höhenmeter
        #expect(h2h.theirScore == 2)    // Pisten, Tempo; Abfahrten gleich
        let me = CrewRider(id: CrewRider.me, name: "Greg", color: "#3A5BF0", stats: mine)
        let alex = CrewRider(id: "a", name: "Alex", color: "#7A5CFF", stats: theirs)
        let old = CrewRider(id: "b", name: "Ben", color: "#7A5CFF", stats: stats(winter: 2025, descent: 90_000, top: 30, pistes: 1))
        let silent = CrewRider(id: "c", name: "Cem", color: "#7A5CFF")
        #expect(CrewRanking.ahead(of: me, in: [alex, old, silent]).map(\.name) == ["Alex"])
        // Ohne Werte oder mit Werten vom letzten Winter steht niemand in der Rangliste
        #expect(CrewRanking.ranked([silent, old, alex, me], by: .descent).map(\.name) == ["Greg", "Alex"])
    }

    @Test func statsAreCompactTolerantAndBounded() throws {
        var s = stats(descent: 41_300, top: 22.4, pistes: 7)
        s.maxLean = 52; s.longestAirtime = 0.9
        s.today = .init(date: .now, runs: 9, descent: 4_120.4, topSpeed: 20.123)
        let data = try JSONEncoder().encode(s)
        #expect(data.count < 260)
        #expect(try JSONDecoder().decode(CrewStats.self, from: data) == s)
        #expect(s.today?.descent == 4_120 && s.today?.topSpeed == 20.12)
        let odd = try JSONDecoder().decode(CrewStats.self, from: Data(#"{"winter":2026,"runs":1e300,"descent":-5,"top":9999,"pistes":"viele","today":7}"#.utf8))
        #expect(odd.runs == 1_000_000 && odd.descent == 0 && odd.topSpeed == 100 && odd.pistes == 0 && odd.today == nil && odd.completion == 0)
    }

    @Test func liveDayIsAddedOnce() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-23T12:00:00+01:00"))
        let base = stats(runs: 30, descent: 10_000, top: 20, pistes: 2)
        let first = base.adding(live: now, runs: 4, descent: 1_500, distance: 9_000, topSpeed: 18)
        #expect(first.days == 6 && first.runs == 34 && first.descent == 11_500 && first.topSpeed == 20)
        #expect(first.today(at: now)?.runs == 4 && first.today(at: now)?.topSpeed == 18)
        // Zweite Aufzeichnung am selben Tag: kein neuer Skitag, heute zählt beides
        let second = first.adding(live: now, runs: 2, descent: 500, distance: 1_000, topSpeed: 25)
        #expect(second.days == 6 && second.today(at: now)?.runs == 6 && second.today(at: now)?.descent == 2_000 && second.topSpeed == 25)
        #expect(second.today(at: now + 86_400) == nil)
        // Neuer Winter beginnt bei null, die Pisten-Sammlung bleibt
        let next = second.adding(live: now + 340 * 86_400, runs: 1, descent: 300, distance: 900, topSpeed: 10)
        #expect(next.winter == 2027 && next.days == 1 && next.runs == 1 && next.pistes == 2)
    }

    @Test func demoFriendLoopsOverRealPistesAndLifts() throws {
        let resort = try resort()
        let net = SkiNetwork(resort: resort)
        let alex = DemoFriend(network: net, resort: resort)
        // Seine Bewertungen gehören zu Pisten, die es gibt
        let rated = Set(DemoFriend.ratings().ratings.keys)
        #expect(rated.count >= 10 && rated.isSubset(of: PisteCollection.numberedPistes(of: resort).keys))
        #expect(DemoFriend.ratings().reports.isEmpty)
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
