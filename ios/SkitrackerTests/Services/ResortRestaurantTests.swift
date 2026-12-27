import Foundation
import Testing
@testable import Skitracker

/// Die mitgelieferte Restaurantliste von Ischgl gegen die Orte auf der Karte.
struct ResortRestaurantTests {
    private let restaurants = ResortLoader().restaurants("ischgl")
    private let huts = ResortLoader().places("ischgl").filter { $0.kind == .hut }

    private func dish(_ name: String, _ price: Double?, _ note: String? = nil) -> ResortRestaurant.Dish { .init(name: name, price: price, note: note) }

    private func hut(id: String = "x", specialties: [String]? = nil, euro: Double? = nil, sections: [ResortRestaurant.Section]) -> ResortRestaurant {
        ResortRestaurant(id: id, summary: "", source: "", specialties: specialties,
                         menu: .init(url: "https://x", currency: "CHF", note: "", sections: sections, euro: euro))
    }

    @Test func everyHutOnTheMapHasAnEntry() {
        #expect(!huts.isEmpty)
        #expect(Set(huts.map(\.id)) == Set(restaurants.keys))
    }

    @Test func menusAreComplete() {
        let menus = restaurants.values.compactMap(\.menu)
        #expect(menus.count == 17)
        for menu in menus {
            #expect(menu.url.hasPrefix("https://"))
            #expect((menu.photos != nil) == menu.url.hasPrefix("https://www.google.com/maps"))
            #expect(menu.photos == nil || menu.note.contains("Google Maps"))
            #expect(["EUR", "CHF"].contains(menu.currency))
            #expect(menu.sections.allSatisfy { s in !s.items.isEmpty && s.items.allSatisfy { (1...300).contains($0.price ?? 1) } })
        }
        // Zu jeder Stimmung steht dabei, woran sie festgemacht ist.
        #expect(restaurants.values.allSatisfy { ($0.mood == nil) == ($0.moodNote == nil) })
        // Jeder Link lässt sich öffnen.
        #expect(restaurants.values.allSatisfy { URL(string: $0.web ?? $0.source) != nil && ($0.menu.map { URL(string: $0.url) != nil } ?? true) })
    }

    @Test func searchFindsNamesAndDishes() {
        let hut = hut(specialties: ["Fondue"], sections: [.init(title: "Süß", items: [dish("Kaiserschmarren", 21)])])
        #expect(hut.matches("", name: "Alm"))
        #expect(hut.matches(" alm ", name: "Alm"))
        #expect(hut.matches("fondue", name: "Alm"))
        #expect(hut.matches("kaiser", name: "Alm"))
        #expect(!hut.matches("Pizza", name: "Alm"))
        #expect(hut.dishes(matching: "KAISER").count == 1)
        #expect(hut.dishes(matching: " ").isEmpty)
    }

    @Test func schnitzelIndexIsTheCheapestAdultSchnitzelWithFries() {
        let kids = ResortRestaurant.Section(title: "Kinder", items: [dish("Kleines Schnitzel mit Pommes", 12)])
        let swiss = hut(euro: 1.08, sections: [.init(title: "Fleisch", items: [
            dish("Wiener Schnitzel", 39, "mit Pommes frites"), dish("Schweineschnitzel mit Pommes", 32), dish("Schnitzel", 20, "mit Kartoffeln"),
            dish("Schnitzel mit Pommes", nil), dish("Burger", 15, "mit Pommes")]), kids])
        #expect(swiss.schnitzel?.name == "Schweineschnitzel mit Pommes")
        #expect(abs((swiss.schnitzelIndex ?? 0) - 34.56) < 0.001)
        #expect(swiss.schnitzelIndexText == "ca. 35 €")
        #expect(hut(sections: [.init(title: "Fleisch", items: [dish("Schnitzel mit Pommes", 28.5)]), kids]).schnitzelIndexText == "28,50 €")
        #expect(hut(sections: [.init(title: "Fleisch", items: [dish("Burger", 15, "mit Pommes")]), kids]).schnitzelIndex == nil)
        #expect(ResortRestaurant(id: "x", summary: "", source: "").schnitzelIndexText == nil)
    }

    @Test func schnitzelIndexOfIschgl() {
        #expect(restaurants.compactMapValues(\.schnitzelIndexText) == [
            "way/51031836": "37 €", "way/51031829": "32 €", "node/247908421": "32 €", "node/249309600": "32 €",
            "way/246634811": "32 €", "way/138957834": "34 €", "node/14078067771": "ca. 35 €",
            // Von Fotos in Google Maps abgelesen.
            "way/138957448": "21,50 €", "node/428167851": "22,50 €", "way/246649713": "22,90 €", "way/51030778": "23 €",
            "node/324007508": "26 €", "node/14078067783": "ca. 33 €",
        ])
    }

    @Test func pagesOpenInGerman() {
        #expect(restaurants.values.flatMap { [$0.web, $0.source].compactMap { $0 } }.allSatisfy { !$0.contains("/en/") })
    }

    @Test func pricesReadLikeOnTheMenu() {
        #expect(ResortRestaurant.price(21, "EUR") == "21 €")
        #expect(ResortRestaurant.price(8.5, "EUR") == "8,50 €")
        #expect(ResortRestaurant.price(9.05, "CHF") == "9,05 CHF")
    }

    /// Nächste zuerst, ohne Standort nach Name; im Schnitzelindex das günstigste zuerst und Unbekannte am Ende.
    @Test func listIsSortedAndFiltered() throws {
        let byName = RestaurantList.entries(places: huts, restaurants: restaurants, filter: .all, sort: .nearest, query: "", from: nil)
        #expect(byName.count == 18)
        #expect(byName.map(\.place.title) == huts.map(\.title))
        let me = try #require(huts.last).point
        let near = RestaurantList.entries(places: huts, restaurants: restaurants, filter: .all, sort: .nearest, query: "", from: me)
        #expect(near.first?.id == huts.last?.id)
        #expect(near.compactMap(\.distance) == near.compactMap(\.distance).sorted())
        let schnitzel = RestaurantList.entries(places: huts, restaurants: restaurants, filter: .all, sort: .schnitzel, query: "", from: nil)
        #expect(schnitzel.first?.restaurant.schnitzelIndexText == "21,50 €")
        #expect(schnitzel.suffix(5).allSatisfy { $0.restaurant.schnitzelIndex == nil })
        let loud = RestaurantList.entries(places: huts, restaurants: restaurants, filter: .party, sort: .nearest, query: "", from: nil)
        #expect(!loud.isEmpty && loud.allSatisfy { $0.restaurant.mood == .party || $0.restaurant.mood == .lively })
    }
}
