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

/// Beschleunigung und Gyroskop (`CMDeviceMotion`, Referenz xArbitraryZVertical: ohne Magnetometer,
/// ruhiger und sparsamer; Nordrichtung kommt aus dem GPS).
///
/// Rate je `SensorPlan.MotionLevel` (25/50/100 Hz). Immer verdichtet zu einem `MotionReading` pro
/// Sekunde (`MotionFeatureExtractor`: Stoß, Vibration, Drehrate, Kurven, G-Kraft, Sprünge); bei
/// „Technik“ und „Maximal“ zusätzlich die Rohdaten als `ImuBatch` (ein Paket pro Sekunde, nie
/// 50–100 Ereignisse pro Sekunde über den Main Actor). Gerechnet wird auf einer eigenen Warteschlange.
/// Die Aufzeichnung hält sie im Lift und in Pausen an (`isPaused`), außer der Plan will sie dort.
/// DEVICE-VERIFY: Verbrauch je Rate über einen Skitag, Updates im Hintergrund, 100 Hz wirklich erreicht.
final class LiveMotionSource: SensorSource, MotionConfigurable {
    let name = "Bewegungssensoren"
    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    /// Angehalten: keine Messungen (Gyroskop aus), der Strom bleibt offen.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            restart()
        }
    }

    /// Rate und Rohdaten laut Plan; „Aus“ hält die Sensoren an.
    var motionLevel: SensorPlan.MotionLevel {
        didSet {
            guard motionLevel != oldValue else { return }
            restart()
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
    private var running = false

    init(level: SensorPlan.MotionLevel = .basic, tuning: MotionTuning = .standard) {
        motionLevel = level
        self.tuning = tuning
    }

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
        restart()
        return stream
    }

    private func restart() {
        guard continuation != nil else { return }
        if running {
            manager.stopDeviceMotionUpdates()
            running = false
        }
        guard !isPaused, motionLevel != .off else { return }
        let box = ExtractorBox(MotionFeatureExtractor(tuning: tuning), raw: motionLevel.storesRaw)
        manager.deviceMotionUpdateInterval = 1 / motionLevel.sampleRate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] data, _ in
            guard let data else { return }
            let (reading, batch) = box.add(data)
            guard reading != nil || batch != nil else { return }
            Task { @MainActor in
                if let reading { _ = self?.continuation?.yield(.motion(reading)) }
                if let batch { _ = self?.continuation?.yield(.imu(batch)) }
            }
        }
        running = true
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        running = false
        continuation?.finish()
        continuation = nil
    }
}

/// Hält Extraktor und Bündler. Nur auf der Warteschlange der `LiveMotionSource` benutzt.
private nonisolated final class ExtractorBox: @unchecked Sendable {
    private var extractor: MotionFeatureExtractor
    private var batcher = ImuBatcher()
    private let raw: Bool

    init(_ extractor: MotionFeatureExtractor, raw: Bool) {
        self.extractor = extractor
        self.raw = raw
    }

    func add(_ d: CMDeviceMotion) -> (MotionReading?, ImuBatch?) {
        let user = Vector3(x: d.userAcceleration.x, y: d.userAcceleration.y, z: d.userAcceleration.z)
        let gravity = Vector3(x: d.gravity.x, y: d.gravity.y, z: d.gravity.z)
        let rotation = Vector3(x: d.rotationRate.x, y: d.rotationRate.y, z: d.rotationRate.z)
        let sample = MotionSample(time: d.timestamp, userAcceleration: user, gravity: gravity, rotationRate: rotation)
        let reading = extractor.add(sample).map { MotionReading(timestamp: Date(coreMotion: d.timestamp), features: $0) }
        guard raw else { return (reading, nil) }
        let q = d.attitude.quaternion
        let imu = ImuSample(uptime: d.timestamp, f: gravity + user, w: rotation,
                            q: Quaternion(x: q.x, y: q.y, z: q.z, w: q.w))
        // Zeitanker: Datum und Laufzeit im selben Moment (FUSION_PLAN 4.2)
        let batch = batcher.add(imu, now: .now, uptime: ProcessInfo.processInfo.systemUptime)
        return (reading, batch)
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
