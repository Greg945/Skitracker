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
}
