import CoreMotion
import Foundation

/// Barometer: relative Höhe (fein, driftet) und, wo vorhanden, die absolute Höhe, die das iPhone
/// selbst aus Barometer und GPS fusioniert (ab iPhone 12, am iPhone 14 geprüft: ±10 m, 1 Hz).
/// Braucht kaum Strom. Im Simulator nicht verfügbar.
/// DEVICE-VERIFY: absolute Höhe im Hintergrund und am Berg (Genauigkeit, Sprünge bei Wetterwechsel).
final class LiveAltitudeSource: SensorSource {
    let name = "Barometer"
    var isAvailable: Bool { CMAltimeter.isRelativeAltitudeAvailable() }

    private let altimeter = CMAltimeter()
    private var continuation: AsyncStream<SensorEvent>.Continuation?
    private var generation = 0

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
        guard isAvailable else {
            continuation.finish()
            return stream
        }
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let reading = AltitudeReading(
                timestamp: Date(coreMotion: data.timestamp),
                relativeAltitude: data.relativeAltitude.doubleValue,
                pressure: data.pressure.doubleValue)
            MainActor.assumeIsolated { _ = self?.continuation?.yield(.altitude(reading)) }
        }
        if CMAltimeter.isAbsoluteAltitudeAvailable() {
            altimeter.startAbsoluteAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                let reading = AbsoluteAltitudeReading(
                    timestamp: Date(coreMotion: data.timestamp),
                    altitude: data.altitude, accuracy: data.accuracy, precision: data.precision)
                MainActor.assumeIsolated { _ = self?.continuation?.yield(.absoluteAltitude(reading)) }
            }
        }
        return stream
    }

    func stop() {
        altimeter.stopRelativeAltitudeUpdates()
        altimeter.stopAbsoluteAltitudeUpdates()
        continuation?.finish()
        continuation = nil
    }
}

/// Bewegungs-Coprozessor (Stillstand, Gehen, Fahrzeug …). Braucht kaum Strom.
final class LiveActivitySource: SensorSource {
    let name = "Bewegung"
    var isAvailable: Bool { CMMotionActivityManager.isActivityAvailable() }

    private let manager = CMMotionActivityManager()
    private var continuation: AsyncStream<SensorEvent>.Continuation?
    private var generation = 0

    func events() -> AsyncStream<SensorEvent> {
        stop()
        let (stream, continuation) = AsyncStream<SensorEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(1_000))
        self.continuation = continuation
        generation += 1
        let current = generation
        continuation.onTermination = { _ in
            Task { @MainActor in if self.generation == current { self.stop() } }
        }
        guard isAvailable else {
            continuation.finish()
            return stream
        }
        manager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            let reading = ActivityReading(activity: activity, received: .now)
            MainActor.assumeIsolated { _ = self?.continuation?.yield(.activity(reading)) }
        }
        return stream
    }

    func stop() {
        manager.stopActivityUpdates()
        continuation?.finish()
        continuation = nil
    }
}

/// Beschleunigung und Gyroskop (`CMDeviceMotion`, Schwerkraft herausgerechnet) mit 25 Hz, verdichtet
/// zu einem `MotionReading` pro Sekunde (`MotionFeatureExtractor`: Stoß, Vibration, Drehrate,
/// Kurven, G-Kraft, Sprünge). Gerechnet wird auf einer eigenen Warteschlange.
/// Läuft für die Technik-Analyse und im Profil „Präzise“. Spart Strom, indem die Aufzeichnung sie
/// im Lift und in Pausen anhält (`isPaused`).
/// DEVICE-VERIFY: Verbrauch über einen Skitag, Updates im Hintergrund.
final class LiveMotionSource: SensorSource, MotionPausable {
    let name = "Bewegungssensoren"
    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    static let sampleRate = 25.0

    /// Angehalten: keine Messungen (Gyroskop aus), der Strom bleibt offen.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue, continuation != nil else { return }
            if isPaused { manager.stopDeviceMotionUpdates() } else { startUpdates() }
        }
    }

    private let manager = CMMotionManager()
    private let tuning: MotionTuning
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.name = "Skitracker.motion"
        q.qualityOfService = .utility
        return q
    }()
    private var continuation: AsyncStream<SensorEvent>.Continuation?
    private var generation = 0

    init(tuning: MotionTuning = .standard) { self.tuning = tuning }

    func events() -> AsyncStream<SensorEvent> {
        stop()
        let (stream, continuation) = AsyncStream<SensorEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(2_000))
        self.continuation = continuation
        generation += 1
        let current = generation
        continuation.onTermination = { _ in
            Task { @MainActor in if self.generation == current { self.stop() } }
        }
        guard isAvailable else {
            continuation.finish()
            return stream
        }
        if !isPaused { startUpdates() }
        return stream
    }

    private func startUpdates() {
        let box = ExtractorBox(MotionFeatureExtractor(tuning: tuning))
        manager.deviceMotionUpdateInterval = 1 / Self.sampleRate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] data, _ in
            guard let data, let reading = box.add(data) else { return }
            Task { @MainActor in _ = self?.continuation?.yield(.motion(reading)) }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        continuation?.finish()
        continuation = nil
    }
}

/// Hält den Extraktor. Nur auf der Warteschlange der `LiveMotionSource` benutzt.
private nonisolated final class ExtractorBox: @unchecked Sendable {
    private var extractor: MotionFeatureExtractor
    init(_ extractor: MotionFeatureExtractor) { self.extractor = extractor }

    func add(_ d: CMDeviceMotion) -> MotionReading? {
        let sample = MotionSample(
            time: d.timestamp,
            userAcceleration: Vector3(x: d.userAcceleration.x, y: d.userAcceleration.y, z: d.userAcceleration.z),
            gravity: Vector3(x: d.gravity.x, y: d.gravity.y, z: d.gravity.z),
            rotationRate: Vector3(x: d.rotationRate.x, y: d.rotationRate.y, z: d.rotationRate.z))
        return extractor.add(sample).map { MotionReading(timestamp: Date(coreMotion: d.timestamp), features: $0) }
    }
}

nonisolated extension ActivityReading {
    /// `received`: Zeitpunkt der Meldung. `CMMotionActivity.startDate` ist der Beginn der
    /// Aktivität und lag am iPhone beim ersten Wert schon 34 s (nach Pausen Stunden) zurück;
    /// als Zeitstempel verfälschte er Startzeit und Laufzeit.
    init(activity: CMMotionActivity, received: Date) {
        let kind: Kind =
            activity.automotive ? .automotive :
            activity.cycling ? .cycling :
            activity.running ? .running :
            activity.walking ? .walking :
            activity.stationary ? .stationary : .unknown
        let confidence: Confidence = switch activity.confidence {
        case .high: .high
        case .medium: .medium
        default: .low
        }
        self.init(timestamp: received, kind: kind, confidence: confidence, since: activity.startDate)
    }
}

nonisolated extension Date {
    /// Wandelt einen CoreMotion-Zeitstempel in ein Datum um. Meist „Sekunden seit Gerätestart“;
    /// `CMAbsoluteAltitudeData` liefert am iPhone 14 (iOS 27) aber Sekunden seit 2001.
    init(coreMotion timestamp: TimeInterval) {
        if timestamp > 300_000_000 {
            self.init(timeIntervalSinceReferenceDate: timestamp)
        } else {
            self.init(timeIntervalSinceNow: timestamp - ProcessInfo.processInfo.systemUptime)
        }
    }
}
