import CoreLocation
import Foundation

/// GPS über `CLLocationManager`. Gewählt statt `CLLocationUpdate.liveUpdates`, weil nur hier
/// Genauigkeit und `distanceFilter` einstellbar sind (Akku-Profile, siehe PLAN 5.4).
/// DEVICE-VERIFY: Hintergrundverhalten und Verbrauch über einen ganzen Skitag.
final class LiveLocationSource: NSObject, SensorSource, LocationConfigurable {
    let name = "GPS"
    var isAvailable: Bool { true }   // Ortungsdienste aus = Berechtigung fehlt, siehe PermissionsService

    var configuration: LocationConfiguration {
        didSet { if configuration != oldValue { apply(configuration) } }
    }

    private let manager = CLLocationManager()
    private var continuation: AsyncStream<SensorEvent>.Continuation?
    private var generation = 0
    private var backgroundSession: CLBackgroundActivitySession?
    /// Bis zum ersten frischen Punkt werden alte (zwischengespeicherte) Standorte verworfen.
    private var hadFreshFix = false
    private var gate = DistanceGate()
    /// Fehler und Unterbrechungen von Core Location fürs Protokoll, gleiche hintereinander nur einmal.
    var onProblem: ((String) -> Void)?
    private var lastProblem: String?
    private let maxAgeAtStart = TrackingTuning.standard.maxLocationAgeAtStart

    init(configuration: LocationConfiguration = .balanced) {
        self.configuration = configuration
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        apply(configuration)
    }

    func events() -> AsyncStream<SensorEvent> {
        stop()
        let (stream, continuation) = AsyncStream<SensorEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(5_000))
        self.continuation = continuation
        generation += 1
        hadFreshFix = false
        gate = DistanceGate()
        lastProblem = nil
        let current = generation
        continuation.onTermination = { _ in
            Task { @MainActor in if self.generation == current { self.stop() } }
        }
        // Muss im Vordergrund starten; hält die Updates danach im Hintergrund am Leben.
        backgroundSession = CLBackgroundActivitySession()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
        return stream
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false   // sonst bleibt der Standort-Pfeil manchmal stehen
        backgroundSession?.invalidate()
        backgroundSession = nil
        continuation?.finish()
        continuation = nil
    }

    private func apply(_ configuration: LocationConfiguration) {
        switch configuration.accuracy {
        case .navigation: manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        case .best: manager.desiredAccuracy = kCLLocationAccuracyBest
        case .tenMeters: manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        case .hundredMeters: manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        }
        // `manager.distanceFilter` bleibt absichtlich unberührt, siehe `DistanceGate`.
        // DEVICE-VERIFY: Verbrauch in Lift und Pause ohne den Mindestabstand von iOS.
    }

    private func note(_ problem: String) {
        guard problem != lastProblem else { return }
        lastProblem = problem
        onProblem?(problem)
    }

    /// `received` = Zeitpunkt des Eintreffens. Am iPhone gemessen (8.12.2026): Der erste Punkt nach
    /// dem Start war 55 s alt (Cache) und kam mehrfach mit gleichem Zeitstempel.
    private func deliver(_ readings: [LocationReading], received: Date) {
        if lastProblem != nil { note("Standort kommt wieder"); lastProblem = nil }
        for r in readings {
            if !hadFreshFix {
                guard received.timeIntervalSince(r.timestamp) <= maxAgeAtStart else { continue }
                hadFreshFix = true
            }
            guard gate.passes(r.coordinate, minimum: configuration.distanceFilter) else { continue }
            continuation?.yield(.location(r))
        }
    }
}

extension LiveLocationSource: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let readings = locations.map(LocationReading.init(location:))
        let received = Date.now
        Task { @MainActor in self.deliver(readings, received: received) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Einzelne Fehler (z. B. kurzzeitig kein Signal) sind normal; der Manager versucht weiter.
        let e = error as NSError
        let text = e.domain == kCLErrorDomain && e.code == CLError.locationUnknown.rawValue ? "kein Signal"
            : e.domain == kCLErrorDomain && e.code == CLError.denied.rawValue ? "Zugriff verweigert" : "\(e.domain) \(e.code)"
        Task { @MainActor in self.note("Standort-Fehler: \(text)") }
    }

    nonisolated func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        Task { @MainActor in self.note("iOS hat den Standort angehalten") }
    }
}

nonisolated extension LocationReading {
    init(location: CLLocation) {
        self.init(
            timestamp: location.timestamp,
            coordinate: GeoPoint(latitude: location.coordinate.latitude,
                                 longitude: location.coordinate.longitude),
            altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
            horizontalAccuracy: location.horizontalAccuracy,
            verticalAccuracy: location.verticalAccuracy >= 0 ? location.verticalAccuracy : nil,
            speed: location.speed >= 0 ? location.speed : nil,
            speedAccuracy: location.speedAccuracy >= 0 ? location.speedAccuracy : nil,
            course: location.course >= 0 ? location.course : nil,
            courseAccuracy: location.courseAccuracy >= 0 ? location.courseAccuracy : nil)
    }
}
