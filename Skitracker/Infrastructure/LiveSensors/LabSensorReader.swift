import CoreLocation
import CoreMotion
import Foundation

/// Liest einen Sensor für das Sensor-Labor mit voller Rate und liefert Messvektoren passend zu
/// `LabSensor.channels` (fehlende Werte `nan`). Nur im Vordergrund, solange die Ansicht offen ist;
/// mit der Aufzeichnung hat das nichts zu tun.
///
/// Im Simulator (keine Sensoren) entstehen künstliche Kurven, damit Ansicht und UI-Tests etwas zeigen.
final class LabSensorReader: NSObject {
    /// (Zeitpunkt, Werte je Kanal). Wird auf dem Main Actor gerufen.
    var onSample: ((Date, [Double]) -> Void)?
    private(set) var isSimulated = false
    private(set) var errorMessage: String?

    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private var location: CLLocationManager?
    private var sensor: LabSensor?
    private var simulation: Task<Void, Never>?

    // Höhen-Vergleich: letzte Werte der drei Quellen
    private var gpsAltitude = Double.nan
    private var absoluteAltitude = Double.nan
    private var barometerRelative: Double?
    private var barometerAnchor: Double?

    static let g = 9.80665

    /// Im Simulator gibt es künstliche Werte, also gilt dort alles als verfügbar.
    static func isAvailable(_ sensor: LabSensor) -> Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return isHardwareAvailable(sensor)
        #endif
    }

    static func isHardwareAvailable(_ sensor: LabSensor) -> Bool {
        let m = CMMotionManager()
        switch sensor {
        case .acceleration: return m.isAccelerometerAvailable
        case .linearAcceleration, .gravity, .attitude, .magnetometer: return m.isDeviceMotionAvailable
        case .gyroscope: return m.isGyroAvailable
        case .pressure: return CMAltimeter.isRelativeAltitudeAvailable()
        case .absoluteAltitude: return CMAltimeter.isAbsoluteAltitudeAvailable()
        case .heading: return CLLocationManager.headingAvailable()
        case .gps, .altitudeComparison: return true
        }
    }

    func start(_ sensor: LabSensor, rate: Double) {
        stop()
        self.sensor = sensor
        errorMessage = nil
        #if targetEnvironment(simulator)
        if sensor != .gps { startSimulation(sensor, rate: rate); return }
        #endif
        guard Self.isHardwareAvailable(sensor) else {
            errorMessage = "Dieser Sensor ist auf diesem Gerät nicht verfügbar."
            return
        }
        let interval = 1 / max(1, rate)
        switch sensor {
        case .acceleration:
            motion.accelerometerUpdateInterval = interval
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                let a = data.acceleration
                self?.emit(data.timestamp, Self.vector(a.x * Self.g, a.y * Self.g, a.z * Self.g, magnitude: true))
            }
        case .gyroscope:
            motion.gyroUpdateInterval = interval
            motion.startGyroUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                let r = data.rotationRate, d = 180 / Double.pi
                self?.emit(data.timestamp, Self.vector(r.x * d, r.y * d, r.z * d, magnitude: true))
            }
        case .linearAcceleration, .gravity, .attitude, .magnetometer:
            motion.deviceMotionUpdateInterval = interval
            let frame: CMAttitudeReferenceFrame = sensor == .magnetometer ? .xMagneticNorthZVertical : .xArbitraryCorrectedZVertical
            motion.startDeviceMotionUpdates(using: frame, to: .main) { [weak self] data, _ in
                guard let data else { return }
                self?.emit(data.timestamp, Self.values(of: data, for: sensor))
            }
        case .pressure, .absoluteAltitude:
            startAltimeter()
        case .heading, .gps:
            startLocation(heading: sensor == .heading)
        case .altitudeComparison:
            startAltimeter()
            startLocation(heading: false)
        }
    }

    func stop() {
        simulation?.cancel()
        simulation = nil
        motion.stopAccelerometerUpdates()
        motion.stopGyroUpdates()
        motion.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
        altimeter.stopAbsoluteAltitudeUpdates()
        location?.stopUpdatingLocation()
        location?.stopUpdatingHeading()
        location = nil
        gpsAltitude = .nan
        absoluteAltitude = .nan
        barometerRelative = nil
        barometerAnchor = nil
    }

    // MARK: Quellen

    private func startAltimeter() {
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data else { return }
                let rel = data.relativeAltitude.doubleValue
                if self.sensor == .pressure {
                    self.emit(data.timestamp, [data.pressure.doubleValue * 10, rel])
                } else {
                    self.barometerRelative = rel
                    self.emitComparison(data.timestamp)
                }
            }
        }
        if CMAltimeter.isAbsoluteAltitudeAvailable() {
            altimeter.startAbsoluteAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data else { return }
                if self.sensor == .absoluteAltitude {
                    self.emit(data.timestamp, [data.altitude, data.accuracy, data.precision])
                } else if self.sensor == .altitudeComparison {
                    self.absoluteAltitude = data.altitude
                    self.emitComparison(data.timestamp)
                }
            }
        }
    }

    private func startLocation(heading: Bool) {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.headingFilter = kCLHeadingFilterNone
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            errorMessage = "Kein Zugriff auf den Standort (Einstellungen → Skitracker → Standort)."
        }
        if heading { manager.startUpdatingHeading() } else { manager.startUpdatingLocation() }
        location = manager
    }

    /// Barometer-Kurve beginnt bei der ersten absoluten Höhe (oder GPS-Höhe), danach nur relativ.
    private func emitComparison(_ timestamp: TimeInterval) {
        var baro = Double.nan
        if let rel = barometerRelative {
            if barometerAnchor == nil {
                let reference = absoluteAltitude.isFinite ? absoluteAltitude : gpsAltitude
                if reference.isFinite { barometerAnchor = reference - rel }
            }
            if let anchor = barometerAnchor { baro = anchor + rel }
        }
        emit(timestamp, [gpsAltitude, absoluteAltitude, baro])
    }

    private func emit(_ timestamp: TimeInterval, _ values: [Double]) {
        onSample?(Date(coreMotion: timestamp), values)
    }

    private func emit(date: Date, _ values: [Double]) {
        onSample?(date, values)
    }

    // MARK: Werte

    private static func vector(_ x: Double, _ y: Double, _ z: Double, magnitude: Bool) -> [Double] {
        magnitude ? [x, y, z, (x * x + y * y + z * z).squareRoot()] : [x, y, z]
    }

    private static func values(of d: CMDeviceMotion, for sensor: LabSensor) -> [Double] {
        switch sensor {
        case .linearAcceleration:
            let a = d.userAcceleration
            return vector(a.x * g, a.y * g, a.z * g, magnitude: true)
        case .gravity:
            let a = d.gravity
            return vector(a.x * g, a.y * g, a.z * g, magnitude: false)
        case .attitude:
            let r = 180 / Double.pi
            return [d.attitude.pitch * r, d.attitude.roll * r, d.attitude.yaw * r]
        case .magnetometer:
            let m = d.magneticField
            guard m.accuracy != .uncalibrated else { return [.nan, .nan, .nan, .nan] }
            return vector(m.field.x, m.field.y, m.field.z, magnitude: true)
        default:
            return []
        }
    }

    // MARK: Simulator

    private func startSimulation(_ sensor: LabSensor, rate: Double) {
        isSimulated = true
        let hz = sensor.supportsRate ? rate : 1
        let channels = sensor.channels.count
        simulation = Task { [weak self] in
            let start = Date.now
            while !Task.isCancelled {
                let t = Date.now.timeIntervalSince(start)
                let values = (0..<channels).map { c in Self.simulated(sensor, channel: c, t: t) }
                self?.emit(date: .now, values)
                try? await Task.sleep(for: .seconds(1 / hz))
            }
        }
    }

    private static func simulated(_ sensor: LabSensor, channel c: Int, t: Double) -> Double {
        let wave = sin(t * (1.3 + Double(c) * 0.7)) + 0.3 * sin(t * 7.1 + Double(c))
        switch sensor {
        case .pressure: return c == 0 ? 1013.25 - 0.02 * wave : 0.4 * wave
        case .absoluteAltitude: return [1820 + 2 * wave, 6, 0.5][c]
        case .altitudeComparison: return [1820 + 9 * wave, 1820 + 2 * sin(t * 0.3), 1820 + sin(t * 0.3)][c]
        case .heading: return c == 2 ? 15 : (180 + 40 * wave).truncatingRemainder(dividingBy: 360)
        case .gravity: return [0.8, 2.1, -9.5][c] + 0.05 * wave
        case .acceleration: return c == 3 ? 9.81 + wave : (c == 2 ? -9.81 : 0) + wave
        default: return 2 * wave
        }
    }
}

extension LabSensorReader: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let values = locations.map { l -> (Date, [Double]) in
            let speed = l.speed >= 0 ? l.speed * 3.6 : .nan
            let speedAcc = l.speedAccuracy >= 0 ? l.speedAccuracy * 3.6 : .nan
            let alt = l.verticalAccuracy >= 0 ? l.altitude : .nan
            let vAcc = l.verticalAccuracy >= 0 ? l.verticalAccuracy : .nan
            let course = l.course >= 0 ? l.course : .nan
            return (l.timestamp, [speed, alt, l.horizontalAccuracy, vAcc, speedAcc, course,
                                  l.coordinate.latitude, l.coordinate.longitude])
        }
        Task { @MainActor in
            for (date, v) in values {
                if self.sensor == .altitudeComparison {
                    self.gpsAltitude = v[1]
                    self.emitComparison(date.timeIntervalSinceReferenceDate)
                } else {
                    self.emit(date: date, v)
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        let v = [heading.magneticHeading, heading.trueHeading >= 0 ? heading.trueHeading : .nan,
                 heading.headingAccuracy >= 0 ? heading.headingAccuracy : .nan]
        let date = heading.timestamp
        Task { @MainActor in self.emit(date: date, v) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {}
}
