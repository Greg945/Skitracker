import Foundation

/// Ein Vektor im Gerätekoordinatensystem (ohne simd/CoreMotion, damit Core frei bleibt).
nonisolated struct Vector3: Hashable, Codable, Sendable {
    var x: Double, y: Double, z: Double

    static let zero = Vector3(x: 0, y: 0, z: 0)
    var length: Double { (x * x + y * y + z * z).squareRoot() }
    func dot(_ o: Vector3) -> Double { x * o.x + y * o.y + z * o.z }
    static func + (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func * (a: Vector3, f: Double) -> Vector3 { Vector3(x: a.x * f, y: a.y * f, z: a.z * f) }
}

/// Eine Messung der Bewegungssensoren (wie `CMDeviceMotion`, Einheiten wie dort).
nonisolated struct MotionSample: Hashable, Sendable {
    /// Sekunden, beliebiger Nullpunkt (z. B. seit Gerätestart).
    var time: TimeInterval
    /// Beschleunigung ohne Schwerkraft, g.
    var userAcceleration: Vector3
    /// Schwerkraft im Gerätesystem, g (Länge ≈ 1, zeigt nach unten).
    var gravity: Vector3
    /// Drehrate, rad/s (Rechte-Hand-Regel).
    var rotationRate: Vector3
}

/// Schwellwerte der Technik-Erkennung aus den Bewegungssensoren. Teil von `TrackingTuning`.
/// DEVICE-VERIFY: Werte mit echten Abfahrten (iPhone in Jacken- oder Hosentasche) prüfen.
nonisolated struct MotionTuning: Codable, Hashable, Sendable {
    /// Glättung der Drehrate um die Senkrechte, s (filtert Wackeln, lässt Kurven durch).
    var yawSmoothing: TimeInterval = 0.3
    /// Ab dieser geglätteten Drehrate zählt eine Kurve nach links bzw. rechts, rad/s.
    var turnYawRate: Double = 0.35
    /// Glättung der Gesamtbeschleunigung für die G-Kraft, s.
    var gSmoothing: TimeInterval = 0.15
    /// Sprünge (`JumpDetector`): Der Median der Gesamtbeschleunigung (g) über dieses Fenster (s) liegt in der Luft unter `lightG`,
    /// im Mittel unter `flightMeanG` und mindestens einmal unter `flightLowestG`.
    var lightG: Double = 0.6
    var flightMeanG: Double = 0.45
    var flightLowestG: Double = 0.35
    var jumpMedianWindow: TimeInterval = 0.105
    /// Die Landung bestätigt den Sprung: so viel g innerhalb dieser Zeit (s).
    var landingG: Double = 1.4
    var landingWindow: TimeInterval = 0.4
    /// Längere Lücken zwischen zwei Messungen (s) brechen einen Flug ab.
    var jumpMaxSampleGap: TimeInterval = 0.2
    /// Ein Sprung braucht so viel Flugzeit (s); kürzer = Bodenwelle oder Laufschritt (gemessen bis 0,24 s).
    var minAirtime: TimeInterval = 0.25
    /// Länger in der Luft ist kein Sprung (z. B. iPhone fällt herunter), s.
    var maxAirtime: TimeInterval = 4
    /// Aufkantwinkel nur ab diesem Tempo schätzen, m/s (darunter zu ungenau).
    var minLeanSpeed: Double = 4
    /// Ab diesem Aufkantwinkel (Grad, Spitze einer Kurve) gilt eine Kurve als geschnitten (Carving).
    var carvingLean: Double = 35
    /// Kleinster Winkel, der als Kurve zählt, Grad.
    var minTurnLean: Double = 8
    /// Kurvenradius r = v/|ω| nur in diesem Bereich (m); außerhalb ist er Rauschen oder Geradeausfahrt.
    var minRadius: Double = 3
    var maxRadius: Double = 200
    /// Live-Kurvenlage: Drehrate des iPhones × Verhältnis Bahn/iPhone (aus fusionierten Abfahrten des Tages,
    /// `TurnSegmentation.bodyTurnRatio`), weil der Oberkörper die Kurven nur teilweise mitdreht.
    /// Startwert 1 (ohne Fusion), begrenzt auf diesen Bereich.
    var minBodyTurnRatio: Double = 1
    var maxBodyTurnRatio: Double = 4

    static let standard = MotionTuning()

    init() {}

    /// Tolerant: neue Felder fehlen in gespeicherten Engine-Zuständen.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MotionTuning()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        yawSmoothing = value(.yawSmoothing, d.yawSmoothing)
        turnYawRate = value(.turnYawRate, d.turnYawRate)
        gSmoothing = value(.gSmoothing, d.gSmoothing)
        lightG = value(.lightG, d.lightG)
        flightMeanG = value(.flightMeanG, d.flightMeanG)
        flightLowestG = value(.flightLowestG, d.flightLowestG)
        jumpMedianWindow = value(.jumpMedianWindow, d.jumpMedianWindow)
        landingG = value(.landingG, d.landingG)
        landingWindow = value(.landingWindow, d.landingWindow)
        jumpMaxSampleGap = value(.jumpMaxSampleGap, d.jumpMaxSampleGap)
        minAirtime = value(.minAirtime, d.minAirtime)
        maxAirtime = value(.maxAirtime, d.maxAirtime)
        minLeanSpeed = value(.minLeanSpeed, d.minLeanSpeed)
        carvingLean = value(.carvingLean, d.carvingLean)
        minTurnLean = value(.minTurnLean, d.minTurnLean)
        minRadius = value(.minRadius, d.minRadius)
        maxRadius = value(.maxRadius, d.maxRadius)
        minBodyTurnRatio = value(.minBodyTurnRatio, d.minBodyTurnRatio)
        maxBodyTurnRatio = value(.maxBodyTurnRatio, d.maxBodyTurnRatio)
    }
}

/// Verdichtet Bewegungssensor-Messungen (25 Hz) zu einem `MotionReading` pro Sekunde: Stoß,
/// Vibration und Drehrate wie bisher, dazu Kurven (Drehrate um die Senkrechte, egal wie das
/// iPhone in der Tasche liegt), G-Kraft und Sprünge (`JumpDetector`).
///
/// Rein und deterministisch, damit es mit künstlichen Kurven und Sprüngen testbar ist.
nonisolated struct MotionFeatureExtractor: Sendable {
    var tuning: MotionTuning
    /// Länge eines Zeitraums, s.
    var window: TimeInterval = 1

    private var start: TimeInterval?
    private var lastTime: TimeInterval?
    private var peak = 0.0, sumAcc = 0.0, sumRot = 0.0, count = 0
    private var yaw = 0.0, peakYaw = 0.0, peakYawTime: TimeInterval?, yawAngle = 0.0
    private var side = 0, switches = 0
    private var g: Double?, maxG = 0.0, minG = Double.infinity
    private var jumps: JumpDetector
    private var airtime = 0.0

    init(tuning: MotionTuning = .standard) {
        self.tuning = tuning
        jumps = JumpDetector(tuning: tuning)
    }

    /// Nimmt eine Messung auf; gibt nach Ablauf eines Zeitraums dessen Zusammenfassung zurück.
    mutating func add(_ s: MotionSample) -> MotionReading.Features? {
        let dt = lastTime.map { min(max(s.time - $0, 0), 0.2) } ?? 0
        lastTime = s.time
        if start == nil { start = s.time }

        let acc = s.userAcceleration.length
        peak = max(peak, acc)
        sumAcc += acc * acc
        let rot = s.rotationRate.length
        sumRot += rot * rot
        count += 1

        // Drehung um die Senkrechte: Schwerkraft zeigt nach unten, also Achse „oben“ = −g.
        // Positiv = gegen den Uhrzeigersinn von oben = Linkskurve.
        let gLen = s.gravity.length
        let rawYaw = gLen > 0.5 ? -s.rotationRate.dot(s.gravity) / gLen : 0
        yaw += (rawYaw - yaw) * Self.alpha(dt, tuning.yawSmoothing)
        yawAngle += rawYaw * dt
        if abs(yaw) > abs(peakYaw) { peakYaw = yaw; peakYawTime = s.time }
        if yaw > tuning.turnYawRate, side != 1 {
            if side == -1 { switches += 1 }
            side = 1
        } else if yaw < -tuning.turnYawRate, side != -1 {
            if side == 1 { switches += 1 }
            side = -1
        }

        // Gesamtbeschleunigung (was ein Beschleunigungsmesser wirklich spürt), in g.
        let total = (s.gravity + s.userAcceleration).length
        let smoothG = g.map { $0 + (total - $0) * Self.alpha(dt, tuning.gSmoothing) } ?? total
        g = smoothG
        maxG = max(maxG, smoothG)
        minG = min(minG, total)
        if let air = jumps.add(time: s.time, g: total) { airtime = max(airtime, air) }

        guard let st = start, s.time - st >= window else { return nil }
        let n = Double(count)
        let span = max(s.time - st, 1e-3)
        let out = MotionReading.Features(
            peakAcceleration: peak, vibration: (sumAcc / n).squareRoot(), rotation: (sumRot / n).squareRoot(),
            sampleCount: count, yawRate: peakYaw, turnSwitches: switches, maxG: maxG,
            minG: minG.isFinite ? minG : 1, airtime: airtime,
            meanYawRate: yawAngle / span, yawAngle: yawAngle, peakAge: s.time - (peakYawTime ?? s.time))
        start = nil
        peak = 0; sumAcc = 0; sumRot = 0; count = 0
        peakYaw = 0; peakYawTime = nil; yawAngle = 0; switches = 0; maxG = 0; minG = .infinity; airtime = 0
        return out
    }

    private static func alpha(_ dt: TimeInterval, _ tau: TimeInterval) -> Double {
        tau > 0 ? min(1, dt / tau) : 1
    }
}

nonisolated extension MotionReading {
    /// Zusammenfassung eines Zeitraums ohne Zeitstempel (den setzt die Quelle).
    struct Features: Hashable, Sendable {
        var peakAcceleration: Double, vibration: Double, rotation: Double, sampleCount: Int
        var yawRate: Double, turnSwitches: Int, maxG: Double, minG: Double, airtime: Double
        /// Mittlere Drehrate um die Senkrechte, rad/s; Winkel in diesem Zeitraum, rad.
        var meanYawRate: Double = 0, yawAngle: Double = 0
        /// Wie lange (s) vor dem Ende des Zeitraums die stärkste Drehrate lag.
        var peakAge: Double = 0
    }

    init(timestamp: Date, features f: Features) {
        self.init(timestamp: timestamp, peakAcceleration: f.peakAcceleration, vibration: f.vibration,
                  rotation: f.rotation, sampleCount: f.sampleCount, yawRate: f.yawRate,
                  turnSwitches: f.turnSwitches, maxG: f.maxG, minG: f.minG, airtime: f.airtime,
                  meanYawRate: f.meanYawRate, yawAngle: f.yawAngle, peakAge: f.peakAge)
    }

    /// Zeitpunkt der stärksten Drehrate (Ende des Zeitraums, wenn unbekannt).
    var peakYawTime: Date { timestamp.addingTimeInterval(-(peakAge ?? 0)) }
}
