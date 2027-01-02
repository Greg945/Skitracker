import CoreLocation
import Foundation
import Observation

/// Deine Ferienwohnung: Marker auf der Karte und Haltestelle im Busplan. Nur auf diesem Gerät, nicht im Backup und nie an Freunde.
@Observable
final class HomeStore {
    struct Home: Codable, Equatable {
        /// So eingegeben, leer = über den Standort oder auf der Karte gesetzt.
        var address = ""
        var latitude: Double?
        var longitude: Double?
        /// Selbst gewählte Haltestelle daheim, nil = die nächste zur Wohnung.
        var stop: String?
        /// Selbst gewählte Haltestelle am Skigebiet, nil = Vorschlag aus dem Plan.
        var valleyStop: String?

        var point: GeoPoint? {
            guard let latitude, let longitude else { return nil }
            return GeoPoint(latitude: latitude, longitude: longitude)
        }
    }

    enum SearchError: Error { case notFound, tooFar, offline }

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "homeSettings"
    /// Weiter weg vom Skigebiet ist es fast sicher ein gleichnamiger Ort.
    private static let maxDistance = 60_000.0

    private(set) var home: Home {
        didSet { if let data = try? JSONEncoder().encode(home) { defaults.set(data, forKey: Self.key) } }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        home = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Home.self, from: $0) } ?? Home()
    }

    /// Andere Wohnung: Die von Hand gewählte Haltestelle daheim gilt nicht mehr.
    func set(_ point: GeoPoint, address: String) {
        home = Home(address: address, latitude: point.latitude, longitude: point.longitude, valleyStop: home.valleyStop)
    }

    func remove() { home = Home(valleyStop: home.valleyStop) }
    /// Wieder die nächste Haltestelle zur Wohnung.
    func useNearestStop() { home.stop = nil }
    func setStop(_ name: String) { home.stop = name }
    func setValleyStop(_ name: String) { home.valleyStop = name }

    /// Sucht die Adresse über den Adressdienst von Apple (braucht Netz) und merkt sie sich.
    func search(_ address: String, near center: GeoPoint?) async throws {
        let found: CLLocationCoordinate2D?
        do {
            found = try await CLGeocoder().geocodeAddressString(address).first?.location?.coordinate
        } catch let error as CLError where error.code == .geocodeFoundNoResult || error.code == .geocodeFoundPartialResult {
            throw SearchError.notFound
        } catch {
            throw SearchError.offline
        }
        guard let found else { throw SearchError.notFound }
        let point = GeoPoint(latitude: found.latitude, longitude: found.longitude)
        if let center, GeoMath.distance(point, center) > Self.maxDistance { throw SearchError.tooFar }
        set(point, address: address)
    }
}
