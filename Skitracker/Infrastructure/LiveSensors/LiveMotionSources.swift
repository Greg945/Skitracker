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
/// zu einem `MotionReading` pro Sekunde (Stoß, Vibration, Drehrate). Nur im Profil „Präzise“,
/// weil das Gyroskop dauerhaft Strom braucht. Gerechnet wird auf einer eigenen Warteschlange.
/// DEVICE-VERIFY: Verbrauch über einen Skitag, Updates im Hintergrund.
final class LiveMotionSource: SensorSource {
    let name = "Bewegungssensoren"
    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    static let sampleRate = 25.0

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.name = "Skitracker.motion"
        q.qualityOfService = .utility
        return q
    }()
    private var continuation: AsyncStream<SensorEvent>.Continuation?
    private var generation = 0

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
        let aggregator = MotionAggregator()
        manager.deviceMotionUpdateInterval = 1 / Self.sampleRate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] data, _ in
            guard let data, let reading = aggregator.add(data) else { return }
            Task { @MainActor in _ = self?.continuation?.yield(.motion(reading)) }
        }
        return stream
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        continuation?.finish()
        continuation = nil
    }
}

/// Sammelt Messungen einer Sekunde. Nur auf der Warteschlange der `LiveMotionSource` benutzt.
private nonisolated final class MotionAggregator: @unchecked Sendable {
    private var start: TimeInterval?
    private var peak = 0.0
    private var sumAcc = 0.0
    private var sumRot = 0.0
    private var count = 0

    func add(_ d: CMDeviceMotion) -> MotionReading? {
        let a = d.userAcceleration, r = d.rotationRate
        let acc2 = a.x * a.x + a.y * a.y + a.z * a.z
        peak = max(peak, acc2.squareRoot())
        sumAcc += acc2
        sumRot += r.x * r.x + r.y * r.y + r.z * r.z
        count += 1
        if start == nil { start = d.timestamp }
        guard let s = start, d.timestamp - s >= 1 else { return nil }
        let n = Double(count)
        let reading = MotionReading(timestamp: Date(coreMotion: d.timestamp), peakAcceleration: peak,
                                    vibration: (sumAcc / n).squareRoot(), rotation: (sumRot / n).squareRoot(),
                                    sampleCount: count)
        start = nil; peak = 0; sumAcc = 0; sumRot = 0; count = 0
        return reading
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
