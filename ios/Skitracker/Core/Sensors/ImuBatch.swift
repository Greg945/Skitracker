import Foundation

/// Einheitsquaternion (Hamilton, x y z w) für die Lage des iPhones, wie `CMQuaternion`.
nonisolated struct Quaternion: Hashable, Codable, Sendable {
    var x: Double, y: Double, z: Double, w: Double

    static let identity = Quaternion(x: 0, y: 0, z: 0, w: 1)

    var conjugate: Quaternion { Quaternion(x: -x, y: -y, z: -z, w: w) }

    var normalized: Quaternion {
        let n = (x * x + y * y + z * z + w * w).squareRoot()
        return n > 0 ? Quaternion(x: x / n, y: y / n, z: z / n, w: w / n) : .identity
    }

    static func * (a: Quaternion, b: Quaternion) -> Quaternion {
        Quaternion(x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
                   y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
                   z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
                   w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }

    /// Dreht einen Vektor: q · v · q*.
    func rotate(_ v: Vector3) -> Vector3 {
        let u = Vector3(x: x, y: y, z: z)
        let t = u.cross(v) * 2
        return v + t * w + u.cross(t)
    }

    /// Rotationsvektor (Achse × Winkel, rad).
    var rotationVector: Vector3 {
        let q = w < 0 ? Quaternion(x: -x, y: -y, z: -z, w: -w) : self
        let s = (q.x * q.x + q.y * q.y + q.z * q.z).squareRoot()
        guard s > 1e-12 else { return Vector3(x: 2 * q.x, y: 2 * q.y, z: 2 * q.z) }
        let angle = 2 * atan2(s, q.w)
        return Vector3(x: q.x / s * angle, y: q.y / s * angle, z: q.z / s * angle)
    }
}

nonisolated extension Vector3 {
    func cross(_ o: Vector3) -> Vector3 {
        Vector3(x: y * o.z - z * o.y, y: z * o.x - x * o.z, z: x * o.y - y * o.x)
    }
    static func - (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static prefix func - (a: Vector3) -> Vector3 { Vector3(x: -a.x, y: -a.y, z: -a.z) }
}

/// Eine einzelne Messung der Bewegungssensoren (FUSION_PLAN 4.2), Einheiten wie CoreMotion.
nonisolated struct ImuSample: Hashable, Codable, Sendable {
    /// CoreMotion-Zeitstempel, Sekunden seit Gerätestart (roh, nicht umgerechnet).
    var uptime: Double
    /// Gesamte Beschleunigung (gravity + userAcceleration) im Gerätesystem, g.
    /// Im Stand flach mit Display nach oben ≈ (0, 0, −1). Spezifische Kraft = −f · 9,80665 m/s².
    var f: Vector3
    /// Drehrate (`rotationRate`), rad/s, von Apple um den Bias korrigiert.
    var w: Vector3
    /// Lage (`attitude.quaternion`), Referenz xArbitraryZVertical (z senkrecht, Nord beliebig).
    var q: Quaternion
}

/// Ein Paket IMU-Messungen (etwa eine Sekunde), mit Zeitanker: `Date.now` und Gerätelaufzeit im
/// selben Moment. Damit lassen sich CoreMotion- und CoreLocation-Zeit sauber verbinden.
nonisolated struct ImuBatch: Hashable, Sendable {
    /// Zeitanker: Datum beim Bündeln …
    var timestamp: Date
    /// … und `ProcessInfo.systemUptime` im selben Moment.
    var anchorUptime: Double
    var samples: [ImuSample]

    /// Datum einer Messung über den Anker des Pakets (nie `Date(coreMotion:)` je Messung).
    func date(of sample: ImuSample) -> Date {
        timestamp.addingTimeInterval(sample.uptime - anchorUptime)
    }
}

/// Bündelt einzelne Messungen zu Paketen (höchstens eins pro `interval`). Rein, damit testbar;
/// läuft in `LiveMotionSource` auf deren eigener Warteschlange.
nonisolated struct ImuBatcher: Sendable {
    var interval: TimeInterval = 1
    private var samples: [ImuSample] = []
    private var firstUptime: Double?

    init(interval: TimeInterval = 1) { self.interval = interval }

    /// Nimmt eine Messung auf. `now`/`uptime`: Datum und Laufzeit beim Eintreffen (Zeitanker).
    mutating func add(_ s: ImuSample, now: Date, uptime: Double) -> ImuBatch? {
        if firstUptime == nil { firstUptime = s.uptime; samples.reserveCapacity(128) }
        samples.append(s)
        guard let first = firstUptime, s.uptime - first >= interval - 1e-6 else { return nil }
        defer { samples.removeAll(keepingCapacity: true); firstUptime = nil }
        return ImuBatch(timestamp: now, anchorUptime: uptime, samples: samples)
    }

    /// Rest abholen (beim Anhalten).
    mutating func flush(now: Date, uptime: Double) -> ImuBatch? {
        guard !samples.isEmpty else { return nil }
        defer { samples.removeAll(keepingCapacity: true); firstUptime = nil }
        return ImuBatch(timestamp: now, anchorUptime: uptime, samples: samples)
    }
}

/// Welche Richtung die Lage-Quaternion beschreibt. Apple dokumentiert das nicht eindeutig, deshalb
/// wird es aus den Daten bestimmt: Drehinkremente müssen zum Gyroskop passen, die Schwerkraft
/// zur gemessenen Beschleunigung.
/// DEVICE-VERIFY: Probe-Test am iPhone (FUSION_PLAN Phase 0).
nonisolated enum QuaternionConvention: String, Codable, Sendable {
    /// q dreht Gerät → Referenz (v_ref = q · v_gerät · q*).
    case deviceToReference
    /// q dreht Referenz → Gerät.
    case referenceToDevice

    /// Drehung Gerät → Referenz.
    func deviceToReference(_ q: Quaternion) -> Quaternion {
        self == .deviceToReference ? q : q.conjugate
    }

    /// Schwerkraftrichtung im Gerätesystem (Länge 1, zeigt nach unten), wie `CMDeviceMotion.gravity`.
    func gravity(_ q: Quaternion) -> Vector3 {
        deviceToReference(q).conjugate.rotate(Vector3(x: 0, y: 0, z: -1))
    }

    /// Bestimmt die Richtung aus Messungen: bevorzugt über Drehinkremente gegen das Gyroskop
    /// (braucht Drehung), sonst über die mittlere Schwerkraft.
    static func detect(_ samples: [ImuSample]) -> QuaternionConvention {
        var errA = 0.0, errB = 0.0, rotating = 0
        for (a, b) in zip(samples, samples.dropFirst()) {
            let dt = b.uptime - a.uptime
            let w = (a.w + b.w) * 0.5
            guard dt > 0, dt < 0.1, w.length > 0.3 else { continue }
            rotating += 1
            let dA = (a.q.conjugate * b.q).rotationVector * (1 / dt)      // Gerät → Referenz
            let dB = (a.q * b.q.conjugate).rotationVector * (1 / dt)      // Referenz → Gerät
            errA += (dA - w).length
            errB += (dB - w).length
        }
        if rotating >= 20 { return errA <= errB ? .deviceToReference : .referenceToDevice }
        var mean = Vector3.zero, gA = Vector3.zero, gB = Vector3.zero
        for s in samples {
            mean = mean + s.f
            gA = gA + QuaternionConvention.deviceToReference.gravity(s.q)
            gB = gB + QuaternionConvention.referenceToDevice.gravity(s.q)
        }
        return (mean - gA).length <= (mean - gB).length ? .deviceToReference : .referenceToDevice
    }
}
