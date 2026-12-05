import CoreMotion
import Foundation

/// Barometer (relative Höhe). Braucht kaum Strom. Im Simulator nicht verfügbar.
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
                timestamp: Date(bootRelative: data.timestamp),
                relativeAltitude: data.relativeAltitude.doubleValue,
                pressure: data.pressure.doubleValue)
            MainActor.assumeIsolated { _ = self?.continuation?.yield(.altitude(reading)) }
        }
        return stream
    }

    func stop() {
        altimeter.stopRelativeAltitudeUpdates()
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
            let reading = ActivityReading(activity: activity)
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

nonisolated extension ActivityReading {
    init(activity: CMMotionActivity) {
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
        self.init(timestamp: activity.startDate, kind: kind, confidence: confidence)
    }
}

nonisolated extension Date {
    /// Wandelt einen Zeitstempel „Sekunden seit Gerätestart“ (CoreMotion) in ein Datum um.
    init(bootRelative timestamp: TimeInterval) {
        self.init(timeIntervalSinceNow: timestamp - ProcessInfo.processInfo.systemUptime)
    }
}
