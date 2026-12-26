import CoreLocation
import Foundation
import Observation

/// Eigener Standort und Blickrichtung (Kompass) für Anzeigen wie den Pistenplan. Misst nur,
/// solange eine Ansicht `start()` gerufen hat; unabhängig von der Aufzeichnung.
@Observable
final class LiveCompass: NSObject, CLLocationManagerDelegate {
    private(set) var location: GeoPoint?
    /// Zeitpunkt und Tempo (m/s) dieser Position.
    @ObservationIgnored private(set) var updated: Date?
    @ObservationIgnored private(set) var speed: Double?
    private(set) var altitude: Double?
    /// Genauigkeit der Position, m.
    private(set) var accuracy: Double?
    /// Blickrichtung in Grad (0 = Nord), nil solange unbekannt.
    private(set) var heading: Double?
    private(set) var isDenied = false

    /// Die Frage nach dem Standort ist noch offen.
    var isUndecided: Bool { manager.authorizationStatus == .notDetermined }

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var users = 0
    @ObservationIgnored private var course: Double?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 2
        manager.headingFilter = 3
    }

    func start() {
        users += 1
        guard users == 1 else { return }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0 else { return }
        MainActor.assumeIsolated {
            location = GeoPoint(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude)
            updated = l.timestamp
            speed = l.speed >= 0 ? l.speed : nil
            altitude = l.verticalAccuracy >= 0 ? l.altitude : nil
            accuracy = l.horizontalAccuracy
            course = l.course >= 0 && l.speed > 2 ? l.course : nil
            if !CLLocationManager.headingAvailable() { heading = course }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        MainActor.assumeIsolated {
            guard newHeading.headingAccuracy >= 0 else { heading = course; return }
            heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated { isDenied = status == .denied || status == .restricted }
    }
}
