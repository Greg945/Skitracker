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
        backgroundSession?.invalidate()
        backgroundSession = nil
        continuation?.finish()
        continuation = nil
    }

    private func apply(_ configuration: LocationConfiguration) {
        switch configuration.accuracy {
        case .best: manager.desiredAccuracy = kCLLocationAccuracyBest
        case .tenMeters: manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        case .hundredMeters: manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        }
        manager.distanceFilter = configuration.distanceFilter > 0
            ? configuration.distanceFilter : kCLDistanceFilterNone
    }

    private func deliver(_ readings: [LocationReading]) {
        readings.forEach { continuation?.yield(.location($0)) }
    }
}

extension LiveLocationSource: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let readings = locations.map(LocationReading.init(location:))
        Task { @MainActor in self.deliver(readings) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Einzelne Fehler (z. B. kurzzeitig kein Signal) sind normal; der Manager versucht weiter.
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
            course: location.course >= 0 ? location.course : nil)
    }
}
