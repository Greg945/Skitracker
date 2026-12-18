import CoreLocation
import CoreMotion
import Foundation
import Observation

/// Beobachtet und fragt die Berechtigungen für Standort und Bewegung an.
/// Standard ist „Beim Verwenden“; „Immer“ wird nur für den optionalen Auto-Start gebraucht.
@Observable
final class PermissionsService: NSObject {
    enum LocationState: String {
        case notDetermined, denied, restricted, whenInUse, always

        var title: String {
            switch self {
            case .notDetermined: "Noch nicht gefragt"
            case .denied: "Abgelehnt"
            case .restricted: "Eingeschränkt"
            case .whenInUse: "Beim Verwenden"
            case .always: "Immer"
            }
        }
        var canTrack: Bool { self == .whenInUse || self == .always }
    }

    private(set) var location: LocationState = .notDetermined
    private(set) var preciseLocation = true
    private(set) var motion: CMAuthorizationStatus = CMMotionActivityManager.authorizationStatus()

    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        refresh()
    }

    func requestWhenInUse() { manager.requestWhenInUseAuthorization() }
    func requestAlways() { manager.requestAlwaysAuthorization() }

    var motionTitle: String {
        switch motion {
        case .authorized: "Erlaubt"
        case .denied: "Abgelehnt"
        case .restricted: "Eingeschränkt"
        case .notDetermined: "Noch nicht gefragt"
        @unknown default: "Unbekannt"
        }
    }

    func refresh() {
        location = switch manager.authorizationStatus {
        case .authorizedAlways: .always
        case .authorizedWhenInUse: .whenInUse
        case .denied: .denied
        case .restricted: .restricted
        default: .notDetermined
        }
        preciseLocation = manager.accuracyAuthorization == .fullAccuracy
        motion = CMMotionActivityManager.authorizationStatus()
    }
}

extension PermissionsService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refresh() }
    }
}
