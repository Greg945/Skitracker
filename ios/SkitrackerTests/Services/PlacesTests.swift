import Foundation
import Testing
@testable import Skitracker

/// Hütten, WCs und Pistenrettung aus dem Ischgl-Paket.
@MainActor
struct PlacesTests {
    private let resort: Resort
    private let places: [ResortPlace]
    private let navigation = NavigationService(defaults: UserDefaults(suiteName: UUID().uuidString)!)

    init() throws {
        resort = try ResortLoader().load("ischgl")
        places = ResortLoader().places("ischgl")
    }

    @Test func packageHasReachableHuts() async throws {
        #expect(places.count { $0.kind == .hut } >= 15 && places.contains { $0.kind == .toilet } && places.contains { $0.kind == .rescue })
        #expect(places.allSatisfy { resort.manifest.contains($0.point) })
        #expect(places.filter { $0.kind == .hut }.allSatisfy { $0.name != nil })
        // Jeder Ort liegt so nah am Netz, dass die Navigation ihn als Ziel annimmt.
        let net = await navigation.prepare(resort: resort)
        let lost = places.filter { net.near($0.point, radius: NavigationService.pointGoalRadius).isEmpty }.map(\.title)
        #expect(lost.isEmpty, "ohne Anschluss: \(lost)")
    }

    /// Wer während einer Neuplanung ein anderes Ziel wählt oder beendet, behält seine Wahl.
    @Test func rerouteNeverOverridesANewChoice() async throws {
        navigation.speaks = false
        let idalp = GeoPoint(latitude: 46.98, longitude: 10.3215)
        let away = try #require(resort.lift(forGroup: "lift:E4")?.line.last)
        let first = try #require(await navigation.preview(to: "lift:B4", from: idalp, resort: resort))
        let second = try #require(await navigation.preview(to: "lift:D1", from: idalp, resort: resort))
        navigation.start(first, goalKey: "lift:B4", at: idalp)
        navigation.update(location: away)   // weit neben der Route: plant neu
        navigation.start(second, goalKey: "lift:D1", at: idalp)
        try await Task.sleep(for: .seconds(1))
        #expect(navigation.goalKey == "lift:D1" && navigation.route == second && navigation.reroutes == 0)
        // Gegenprobe: Ohne neue Wahl wird wirklich neu geplant.
        let other = NavigationService(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        other.speaks = false
        await other.prepare(resort: resort)
        other.start(first, goalKey: "lift:B4", at: idalp)
        other.update(location: away)
        try await Task.sleep(for: .seconds(1))
        #expect(other.goalKey == "lift:B4" && other.reroutes == 1)
    }

    /// Schließt unterwegs ein Lift auf der Route, geht es anders weiter oder man erfährt es.
    @Test func closureOnTheRouteLeadsAroundIt() async throws {
        navigation.speaks = false
        let idalp = GeoPoint(latitude: 46.98, longitude: 10.3215)
        let first = try #require(await navigation.preview(to: "lift:D1", from: idalp, resort: resort))
        let lift = try #require(first.steps.dropFirst().first { $0.kind == .lift && $0.key != "lift:D1" }?.key)
        navigation.start(first, goalKey: "lift:D1", at: idalp)
        navigation.update(location: idalp)
        // Daheim (außerhalb des Skigebiets): Der Fortschritt bleibt, und es wird nicht neu geplant.
        let along = navigation.progress?.along
        navigation.update(location: GeoPoint(latitude: 48.14, longitude: 11.58))
        #expect(along != nil && navigation.progress?.along == along)
        try await Task.sleep(for: .milliseconds(300))
        #expect(navigation.reroutes == 0)

        navigation.closedGroups = { [lift] }
        navigation.update(location: idalp)
        try await Task.sleep(for: .seconds(1))
        let avoids = navigation.route?.steps.contains { $0.key == lift } == false
        #expect(avoids || navigation.blocked == [resort.title(forGroup: lift)])
        #expect(navigation.goalKey == "lift:D1")

        // Alles zu: kein anderer Weg, die alte Route bleibt, und nach dem Öffnen verschwindet der Hinweis.
        let all = Set(resort.lifts.map(\.groupKey))
        navigation.start(first, goalKey: "lift:D1", at: idalp)
        navigation.closedGroups = { all }
        navigation.update(location: idalp)
        try await Task.sleep(for: .seconds(1))
        #expect(navigation.route == first)
        #expect(!navigation.blocked.isEmpty)
        navigation.closedGroups = { [] }
        navigation.update(location: idalp)
        #expect(navigation.blocked.isEmpty)
    }

    @Test func nearestIsTheFastestRoute() async throws {
        let idalp = GeoPoint(latitude: 46.98, longitude: 10.3215)
        let huts = places.filter { $0.kind == .hut }
        let best = try #require(await navigation.nearest(of: huts, from: idalp, resort: resort))
        for hut in huts {
            guard let r = await navigation.preview(to: .point(hut.point, title: hut.title), from: idalp, resort: resort) else { continue }
            #expect(r.time >= best.route.time)
        }
        #expect(best.route.time < 300)
        // Von jeder Bergstation aus findet sich (mit allen Pisten) ein WC.
        navigation.ability = .expert
        let toilets = places.filter { $0.kind == .toilet }
        for key in ["lift:A1", "lift:B4", "lift:E4", "lift:D1", "lift:N1"] {
            guard let top = resort.lift(forGroup: key)?.line.last else { continue }
            let found = await navigation.nearest(of: toilets, from: top, resort: resort)
            #expect(found != nil, "kein Weg zum WC von \(key)")
        }
        #expect(await navigation.nearest(of: [], from: idalp, resort: resort) == nil)
    }

    // MARK: Startort

    /// Von jeder wählbaren Station und jeder Piste oben kommt man ins Netz.
    @Test func everySelectableStartIsOnTheNetwork() async throws {
        let net = await navigation.prepare(resort: resort)
        for key in Set(resort.lifts.map(\.groupKey)) {
            for end in [Resort.StationEnd.bottom, .top] {
                let p = try #require(resort.station(end, ofLift: key), "\(key) ohne Station")
                #expect(!net.near(p, radius: net.tuning.startRadius).isEmpty, "\(key) \(end)")
            }
        }
        for key in Set(resort.pistes.filter { !$0.isArea && $0.ref?.isEmpty == false }.map(\.groupKey)) {
            let p = try #require(resort.top(ofPiste: key), "\(key) ohne Anfang")
            #expect(!net.near(p, radius: net.tuning.startRadius).isEmpty, "\(key)")
        }
    }

    /// Mehrere Sektionen: Tal ist ganz unten in Ischgl, Berg ganz oben auf der Idalp.
    @Test func stationsSpanAllSections() throws {
        let sections = resort.lifts.filter { $0.groupKey == "lift:A1" }
        #expect(sections.count > 1)
        let bottom = try #require(resort.station(.bottom, ofLift: "lift:A1"))
        let top = try #require(resort.station(.top, ofLift: "lift:A1"))
        #expect(sections.allSatisfy { GeoMath.distance(bottom, top) >= GeoMath.length(of: $0.line) * 0.9 })
    }

    /// Ein Tipp neben die Piste springt auf sie, weit weg von allem passiert nichts.
    @Test func tapSnapsToTheNearestPiste() async throws {
        let net = await navigation.prepare(resort: resort)
        let piste = try #require(resort.pistes.first { !$0.isArea && $0.ref?.isEmpty == false && $0.line.count > 6 })
        let on = piste.line[piste.line.count / 2]
        let entry = try #require(net.entry(near: on))
        #expect(GeoMath.distance(entry.point, on) < 25 && entry.key != nil)
        let beside = GeoPoint(latitude: on.latitude + 0.0002, longitude: on.longitude)   // rund 22 m daneben
        #expect(GeoMath.distance(try #require(net.entry(near: beside)).point, beside) <= 25)
        #expect(net.entry(near: GeoPoint(latitude: 48.1, longitude: 11.6)) == nil)
    }

    /// Der gewählte Start ändert den Weg wirklich.
    @Test func routeBeginsAtTheChosenStart() async throws {
        navigation.ability = .expert
        let a = try #require(resort.station(.top, ofLift: "lift:A1")), b = try #require(resort.station(.top, ofLift: "lift:E4"))
        for start in [a, b] {
            let route = try #require(await navigation.preview(to: "lift:B4", from: start, resort: resort))
            #expect(GeoMath.distance(try #require(route.line.first), start) <= 200)
        }
    }
}
