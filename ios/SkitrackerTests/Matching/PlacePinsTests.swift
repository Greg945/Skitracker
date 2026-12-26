import Foundation
import Testing
@testable import Skitracker

/// Schildchen der Hütten und WCs auf der Karte (echtes Ischgl-Paket).
@MainActor
struct PlacePinsTests {
    private let places = ResortLoader().places("ischgl").filter { $0.kind != .rescue }

    /// Einfache Projektion: `metersPerPoint` Meter je Punkt.
    private func screen(_ metersPerPoint: Double) -> (GeoPoint) -> CGPoint {
        let projection = LocalProjection(origin: GeoPoint(latitude: 46.97, longitude: 10.32))
        return { p in
            let m = projection.project(p)
            return CGPoint(x: m.east / metersPerPoint, y: -m.north / metersPerPoint)
        }
    }

    @Test func toiletAtAHutStandsBesideIt() {
        let all = PlacePins(places)
        #expect(all.pins.count == places.count)
        #expect(all.pins.contains { $0.isBeside })
        #expect(all.pins.filter { $0.place.kind == .hut }.allSatisfy { !$0.isBeside })
        // Ohne Hütten auf der Karte steht jedes WC an seinem Ort.
        #expect(PlacePins(places.filter { $0.kind == .toilet }).pins.allSatisfy { !$0.isBeside })
    }

    /// Hütte und WC im selben Haus lassen sich trotzdem einzeln antippen, auch in der Übersicht.
    @Test(arguments: [(5.0, 1.0), (45.0, 0.6)])
    func bothCanBeTapped(metersPerPoint: Double, scale: Double) throws {
        let hut = ResortPlace(id: "h", kind: .hut, name: "Alm", lat: 46.97, lon: 10.32)
        let toilet = ResortPlace(id: "t", kind: .toilet, name: nil, lat: 46.9701, lon: 10.3201)
        let pins = PlacePins([hut, toilet]), toScreen = screen(metersPerPoint)
        for pin in pins.pins {
            let center = PlacePins.center(pin, at: toScreen(pin.place.point), scale: scale)
            #expect(pins.pick(at: center, scale: scale, toScreen: toScreen) == pin.place)
        }
    }

    @Test func tapBesideThePinsFindsNothing() {
        let hut = ResortPlace(id: "h", kind: .hut, name: "Alm", lat: 46.97, lon: 10.32)
        let toScreen = screen(5), center = toScreen(hut.point)
        let pins = PlacePins([hut])
        #expect(pins.pick(at: CGPoint(x: center.x + 20, y: center.y), scale: 1, toScreen: toScreen) == hut)
        #expect(pins.pick(at: CGPoint(x: center.x + 24, y: center.y), scale: 1, toScreen: toScreen) == nil)
        #expect(PlacePins([]).pick(at: center, scale: 1, toScreen: toScreen) == nil)
    }

    @Test func pinsGrowWithTheZoom() {
        #expect(PlacePins.scale(atZoom: 8) == 0.6)
        #expect(PlacePins.scale(atZoom: 11.5) > 0.6 && PlacePins.scale(atZoom: 11.5) < 1)
        #expect(PlacePins.scale(atZoom: 16) == 1)
    }

    @Test func surroundingsNamePisteAndLift() throws {
        let resort = try ResortLoader().load("ischgl")
        let alpTrida = try #require(places.first { $0.name == "Alp Trida" })
        let around = PlaceSurroundings(of: alpTrida, resort: resort)
        #expect(around.piste?.ref?.isEmpty == false)
        #expect(around.lift != nil)
        // Weit weg vom Gebiet gibt es nichts zu nennen.
        let far = ResortPlace(id: "x", kind: .hut, name: "Fern", lat: 47.2, lon: 10.9)
        let nothing = PlaceSurroundings(of: far, resort: resort)
        #expect(nothing.piste == nil && nothing.lift == nil)
    }
}
