import CoreLocation
import CoreMotion
import Foundation
import Observation

/// Beobachtet und fragt die Berechtigungen für Standort und Bewegung an.
/// Standard ist „Beim Verwenden“; „Immer“ brauchen nur der Auto-Start und der Neustart nach einem Abbruch (`RecordingGuard`).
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
    /// Was am Standort fehlt, damit ein Skitag aufgezeichnet werden kann.
    enum LocationProblem: Equatable {
        case denied, imprecise

        var text: String {
            switch self {
            case .denied: String(localized: "Skitracker darf deinen Standort nicht sehen und kann nichts aufzeichnen. Tippe hier → Standort → Beim Verwenden.")
            case .imprecise: String(localized: "„Genauer Standort“ ist aus, so werden keine Abfahrten erkannt. Tippe hier → Standort → Genauer Standort.")
            }
        }
    }

    static func problem(location: LocationState, precise: Bool) -> LocationProblem? {
        switch location {
        case .denied, .restricted: .denied
        case .notDetermined: nil   // iOS fragt beim Start
        case .whenInUse, .always: precise ? nil : .imprecise
        }
    }

    var locationProblem: LocationProblem? { Self.problem(location: location, precise: preciseLocation) }
    /// Neues Problem mit dem Standort, z. B. mitten am Tag in den iOS-Einstellungen abgeschaltet.
    @ObservationIgnored var onLocationProblem: ((LocationProblem) -> Void)?

    private(set) var motion: CMAuthorizationStatus = CMMotionActivityManager.authorizationStatus()

    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        refresh()
    }

    func requestWhenInUse() { manager.requestWhenInUseAuthorization() }
    func requestAlways() {
        askedAlways = true
        manager.requestAlwaysAuthorization()
    }

    /// iOS fragt nur ein einziges Mal nach „Immer“, danach geht es nur noch in den iOS-Einstellungen.
    private(set) var askedAlways = UserDefaults.standard.bool(forKey: "askedAlwaysLocation") {
        didSet { UserDefaults.standard.set(askedAlways, forKey: "askedAlwaysLocation") }
    }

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
        let before = locationProblem
        location = switch manager.authorizationStatus {
        case .authorizedAlways: .always
        case .authorizedWhenInUse: .whenInUse
        case .denied: .denied
        case .restricted: .restricted
        default: .notDetermined
        }
        preciseLocation = manager.accuracyAuthorization == .fullAccuracy
        motion = CMMotionActivityManager.authorizationStatus()
        if let problem = locationProblem, problem != before { onLocationProblem?(problem) }
    }
}

extension PermissionsService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.refresh() }
    }
}
