import Foundation
import simd

/// Schwellwerte und Rauschwerte der Fusion (FUSION_PLAN 5.2–5.4). Teil von `TrackingTuning`.
/// Startwerte aus der Python-Referenz (`Tools/reference_pipeline/skitrack/eskf.py`).
/// DEVICE-VERIFY: Rauschwerte mit echten Abfahrten nachjustieren (Vibration auf Piste/Eis/Buckel).
nonisolated struct FusionTuning: Codable, Hashable, Sendable {
    /// Woher die Drehung zwischen zwei Messungen kommt.
    enum AttitudeSource: String, Codable, Sendable {
        /// aus Apples Lage-Quaternion (intern hochfrequent integriert, ohne Coning-Fehler)
        case apple
        /// aus dem Gyroskop, trapezförmig integriert
        case gyro
    }

    var attitudeSource: AttitudeSource = .apple
    /// Rauschdichten (inkl. Vibration)
    var accNoise = 0.1              // m/s²/√Hz
    var gyroNoise = 0.005           // rad/s/√Hz
    var accBiasWalk = 1e-3          // m/s²/√s
    var gyroBiasWalk = 2e-5         // rad/s/√s
    /// Anfangsunsicherheiten
    var initRollPitchDeg = 2.0
    var initYawDeg = 20.0
    var initVelocity = 0.1
    /// Start im Stillstand nur, wenn der (von GPS bestätigte) Stillstand so bald nach dem Anfang beginnt, s
    var initStandstillWithin = 2.0
    /// Start in Fahrt: GPS-Geschwindigkeit höchstens so weit vom Start entfernt, s
    var initGpsMaxGap = 3.0
    /// … plus Unsicherheit für Tempoänderung bis zum Start, m/s je s
    var initSpeedChange = 2.0
    /// … senkrecht 0 mit dieser Unsicherheit, m/s
    var initVerticalVelocity = 1.0
    /// … ohne passenden GPS-Fix: v = 0 mit dieser Unsicherheit, m/s
    var initVelocityUnknown = 10.0
    var initAccBias = 0.15
    /// Bei Apple-Lage modelliert der Gyro-Bias nur deren langsame Drift: klein.
    var initGyroBiasApple = 0.002
    var initGyroBiasGyro = 0.02
    /// GPS: σ = Genauigkeit × Faktor
    var gpsPositionScale = 1.0
    var gpsUseVelocity = true
    /// Fehlende Angaben
    var defaultSpeedAccuracy = 0.5
    var defaultCourseAccuracyDeg = 15.0
    var minCrossTrackSigma = 0.3   // m/s
    var slowSpeed = 1.0            // m/s: darunter Richtung unbekannt, v ≈ 0
    /// Nach so vielen abgelehnten Messungen gleicher Art in Folge trotzdem annehmen.
    var maxConsecutiveRejects = 5
    /// Barometer
    var baroSigma = 0.25            // m
    var baroBiasWalk = 0.02         // m/√s
    var initBaroBias = 5.0          // m
    /// Stillstand (ZUPT/ZARU) nur, wenn GPS langsamer ist als das
    var zuptSigma = 0.03            // m/s
    var zaruSigma = 0.003           // rad/s
    var zuptRate = 5.0              // Hz
    var zuptMaxGpsSpeed = 1.0       // m/s
    var staticWindow = 0.5          // s
    var staticAccStd = 0.2          // m/s²
    var staticGyroMax = 0.12        // rad/s
    var staticMinDuration = 0.5     // s
    /// Glättung und Yaw-Suche
    var nodeRate = 5.0              // Hz
    var yawHypotheses = 12
    var yawWindowAfterMotion = 45.0 // s
    var yawMotionSpeed = 2.0        // m/s
    /// Score-Abstand bester/zweitbester Hypothese, darunter „Lage unsicher“.
    var yawUncertainGap = 4.0
    /// Ausgabe
    var outputRate = 25.0           // Hz
    var bodySpeedWindow = 2.0       // s
    /// Rand um die Abfahrt (Stillstand, Initialisierung), s
    var margin = 20.0
    /// Umstecken: Schwerkraftrichtung im Gerät dreht sich dauerhaft um mehr als das …
    var repositionAngleDeg = 30.0
    /// … für mindestens so lange
    var repositionDuration = 3.0    // s
    /// Kürzere Teilstücke werden nicht fusioniert, s
    var minSegmentDuration = 20.0
    /// Teilstück nach dem Umstecken: Höhe und Barometer-Versatz aus dem Ende des vorigen, mit diesen σ (m)
    /// (KORREKTUR2 2.2), Geschwindigkeit mit diesem σ (m/s).
    var carrySigmaHeight = 0.5
    var carrySigmaBaroBias = 0.5
    var carrySigmaVelocity = 0.5
    /// Erstes Teilstück: Starthöhe aus dem Median der GPS-Höhen der ersten so vielen Sekunden.
    var initHeightWindow = 10.0
    /// Geländemodell auf der Abfahrt (KORREKTUR2 1.5): Handy so hoch über dem Boden (m), σ = Basis + Faktor · tan(Neigung)
    // DEVICE-VERIFY: Höhenmodell gegen Barometer an echten Abfahrten (< 3 m RMS erwartet), Abstand Handy–Boden 1 m.
    var groundClearance = 1.0
    var groundSigma = 3.0
    var groundSigmaSlope = 3.0

    static let standard = FusionTuning()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var t = FusionTuning()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        t.attitudeSource = value(.attitudeSource, t.attitudeSource)
        t.accNoise = value(.accNoise, t.accNoise)
        t.gyroNoise = value(.gyroNoise, t.gyroNoise)
        t.accBiasWalk = value(.accBiasWalk, t.accBiasWalk)
        t.gyroBiasWalk = value(.gyroBiasWalk, t.gyroBiasWalk)
        t.gpsPositionScale = value(.gpsPositionScale, t.gpsPositionScale)
        t.baroSigma = value(.baroSigma, t.baroSigma)
        t.zuptSigma = value(.zuptSigma, t.zuptSigma)
        t.yawHypotheses = value(.yawHypotheses, t.yawHypotheses)
        t.outputRate = value(.outputRate, t.outputRate)
        self = t
    }
}

/// Eingabe der Fusion für eine Abfahrt: GPS, Barometer und IMU auf einer gemeinsamen Zeitachse
/// (Sekunden ab `startDate`) und im lokalen ENU-System (`frame`).
nonisolated struct FusionInput: Sendable {
    typealias V = SIMD3<Double>

    struct Gnss: Sendable {
        var t: Double
        var position: V
        var sigma: V
        /// horizontale Geschwindigkeit (Ost, Nord) und ihre Kovarianz (xx, xy, yy)
        var velocity: SIMD2<Double>
        var velocityCov: SIMD3<Double>
        var hasVelocity: Bool
        var speed: Double?
        /// vertikale Genauigkeit laut iOS (m), nil = unbekannt
        var verticalAccuracy: Double? = nil
    }

    struct Baro: Sendable {
        var t: Double
        /// relative Barometer-Höhe, m
        var height: Double
        /// Barometer passt hier zum GPS (Prüfung über die Abfahrt, KORREKTUR2 2.1); sonst kein Update.
        var usable = true
    }

    /// Geländehöhe unter dem Fix plus Abstand zum Boden (KORREKTUR2 1.5), nur auf der Abfahrt selbst.
    struct Ground: Sendable {
        var t: Double
        /// Höhe im ENU-System (U), m
        var up: Double
        var sigma: Double
    }

    struct Imu: Sendable {
        var t: Double
        /// spezifische Kraft im Gerätesystem, m/s² (im Stand ≈ +9,81 nach oben)
        var f: V
        /// Drehrate, rad/s
        var w: V
        /// Lage Gerät → Referenz (Nordrichtung beliebig)
        var q: Quaternion
    }

    var frame: LocalFrame
    var startDate: Date
    var gnss: [Gnss]
    var baro: [Baro]
    var imu: [Imu]
    /// Erkannte Richtung der Apple-Quaternion.
    var convention: QuaternionConvention
    var ground: [Ground] = []

    /// Anteil der Barometer-Messungen, die zum GPS passen (1 ohne Barometer-Ausfall).
    var baroUsableShare: Double? {
        baro.isEmpty ? nil : Double(baro.count { $0.usable }) / Double(baro.count)
    }

    static let standardGravity = 9.80665

    var duration: Double { (imu.last?.t ?? 0) - (imu.first?.t ?? 0) }

    /// Baut die Eingabe aus Sensordaten im Zeitraum `from…to` (plus `tuning.margin`).
    /// nil, wenn zu wenig GPS oder IMU vorhanden ist.
    static func make(locations: [LocationReading], altitudes: [AltitudeReading], batches: [ImuBatch],
                     from: Date, to: Date, tuning: FusionTuning = .standard,
                     terrain: (any ElevationModel)? = nil, vertical: VerticalTuning = .standard) -> FusionInput? {
        let start = from.addingTimeInterval(-tuning.margin)
        let end = to.addingTimeInterval(tuning.margin)
        let fixes = locations.filter { $0.timestamp >= start && $0.timestamp <= end && $0.horizontalAccuracy > 0 }
            .sorted { $0.timestamp < $1.timestamp }
        let relevant = batches.filter { $0.timestamp >= start.addingTimeInterval(-2) && $0.timestamp <= end.addingTimeInterval(2) }
        guard fixes.count >= 5, !relevant.isEmpty else { return nil }

        // Zeitbasis: Versatz Datum − Laufzeit über alle Pakete robust (Median) schätzen (FUSION_PLAN 4.2)
        let offsets = relevant.map { $0.timestamp.timeIntervalSinceReferenceDate - $0.anchorUptime }.sorted()
        let offset = offsets[offsets.count / 2]
        let t0 = start.timeIntervalSinceReferenceDate
        var raw: [ImuSample] = []
        raw.reserveCapacity(relevant.reduce(0) { $0 + $1.samples.count })
        for b in relevant { raw.append(contentsOf: b.samples) }
        raw.sort { $0.uptime < $1.uptime }
        let convention = QuaternionConvention.detect(raw)
        var imu: [Imu] = []
        imu.reserveCapacity(raw.count)
        var lastT = -Double.infinity
        for s in raw {
            let t = s.uptime + offset - t0
            guard t >= 0, t <= end.timeIntervalSinceReferenceDate - t0, t > lastT + 1e-4 else { continue }
            lastT = t
            imu.append(Imu(t: t, f: V(-s.f.x, -s.f.y, -s.f.z) * standardGravity,
                           w: V(s.w.x, s.w.y, s.w.z), q: convention.deviceToReference(s.q)))
        }
        guard imu.count >= 50 else { return nil }

        let alts = fixes.compactMap(\.altitude).sorted()
        let first = fixes[0]
        let frame = LocalFrame(latitude: first.coordinate.latitude, longitude: first.coordinate.longitude,
                               altitude: alts.isEmpty ? 0 : alts[alts.count / 2])
        var gnss: [Gnss] = []
        for r in fixes {
            let enu = frame.enu(latitude: r.coordinate.latitude, longitude: r.coordinate.longitude,
                                altitude: r.altitude ?? frame.altitude)
            let h = max(r.horizontalAccuracy, 1)
            let vAcc = r.verticalAccuracy.flatMap { $0 > 0 ? $0 : nil }
            // senkrecht σ = max(vAcc, 3 m) · √2 wie im VerticalEstimator (KORREKTUR2 2.3)
            let sigmaUp = r.altitude == nil ? 1e3
                : max(vAcc ?? 2.5 * h, vertical.minGPSSigma) * vertical.gpsSigmaFactor
            let sigma = V(h, h, sigmaUp)
            var g = Gnss(t: r.timestamp.timeIntervalSinceReferenceDate - t0, position: V(enu.e, enu.n, enu.u),
                         sigma: sigma, velocity: .zero, velocityCov: SIMD3(1, 0, 1), hasVelocity: false,
                         speed: r.speed.flatMap { $0 >= 0 ? $0 : nil },
                         verticalAccuracy: r.altitude == nil ? nil : vAcc)
            if let s = g.speed {
                let sacc = max(r.speedAccuracy.flatMap { $0 > 0 ? $0 : nil } ?? tuning.defaultSpeedAccuracy, 0.1)
                if s >= tuning.slowSpeed, let course = r.course, course >= 0 {
                    let b = course * .pi / 180
                    let cacc = max(r.courseAccuracy.flatMap { $0 > 0 ? $0 : nil } ?? tuning.defaultCourseAccuracyDeg, 1)
                    let u = SIMD2(sin(b), cos(b)), w = SIMD2(cos(b), -sin(b))
                    let along = sacc * sacc
                    let cross = pow(max(s * cacc * .pi / 180, tuning.minCrossTrackSigma), 2)
                    g.velocity = s * u
                    g.velocityCov = SIMD3(along * u.x * u.x + cross * w.x * w.x,
                                          along * u.x * u.y + cross * w.x * w.y,
                                          along * u.y * u.y + cross * w.y * w.y)
                    g.hasVelocity = true
                } else if s < tuning.slowSpeed {
                    let v = pow(s + sacc, 2)
                    g.velocityCov = SIMD3(v, 0, v)
                    g.hasVelocity = true
                }
            }
            gnss.append(g)
        }
        var baro = altitudes.filter { $0.timestamp >= start && $0.timestamp <= end }
            .sorted { $0.timestamp < $1.timestamp }
            .map { Baro(t: $0.timestamp.timeIntervalSinceReferenceDate - t0, height: $0.relativeAltitude) }
        markUsableBarometer(&baro, gnss: gnss, tuning: vertical)

        // Geländemodell nur auf der Abfahrt selbst (im Rand davor kann man noch im Lift sitzen)
        var ground: [Ground] = []
        if let terrain {
            let a = from.timeIntervalSinceReferenceDate - t0, b = to.timeIntervalSinceReferenceDate - t0
            for (r, g) in zip(fixes, gnss) where g.t >= a && g.t <= b {
                let lat = r.coordinate.latitude, lon = r.coordinate.longitude
                guard let dem = terrain.elevation(latitude: lat, longitude: lon) else { continue }
                let slope = terrain.slope(latitude: lat, longitude: lon)?.degrees ?? 0
                let up = frame.enu(latitude: lat, longitude: lon, altitude: dem + tuning.groundClearance).u
                ground.append(Ground(t: g.t, up: up,
                                     sigma: tuning.groundSigma + tuning.groundSigmaSlope * tan(min(slope, 60) * .pi / 180)))
            }
        }
        return FusionInput(frame: frame, startDate: start, gnss: gnss, baro: baro, imu: imu, convention: convention,
                           ground: ground)
    }

    /// Prüft das Barometer nicht-kausal gegen die GPS-Höhe (zentrierter Median über 15 Fixes, Fenster ±90 s,
    /// wie der `VerticalEstimator`) und markiert unplausible Messungen (KORREKTUR2 2.1).
    static func markUsableBarometer(_ baro: inout [Baro], gnss: [Gnss], tuning: VerticalTuning) {
        let fixes = gnss.filter { tuning.isReliable(verticalAccuracy: $0.verticalAccuracy) }
        guard fixes.count >= tuning.referenceFixes, baro.count > 1 else { return }
        let (values, counts) = VerticalReanalysis.medianReference(fixes.map(\.position.z), times: fixes.map(\.t), tuning: tuning)
        let ref: [(t: Double, h: Double)] = fixes.indices.map { (fixes[$0].t, values[$0]) }
        func baroAt(_ t: Double) -> Double? {
            guard let j = baro.firstIndex(where: { $0.t >= t }) else { return t - baro[baro.count - 1].t < 2 ? baro.last?.height : nil }
            if j == 0 { return baro[0].t - t < 2 ? baro[0].height : nil }
            let a = baro[j - 1], b = baro[j]
            return a.height + (b.height - a.height) * (t - a.t) / max(b.t - a.t, 1e-6)
        }
        let pairs = ref.indices.compactMap { k -> (t: Double, ref: Double, baro: Double)? in
            guard tuning.isMoving(speed: fixes[k].speed), counts[k] >= tuning.minReferenceFixes,
                  let b = baroAt(ref[k].t) else { return nil }
            return (ref[k].t, ref[k].h, b)
        }
        let noise = tuning.referenceNoise(verticalAccuracies: fixes.compactMap(\.verticalAccuracy))
        var verdict: [(t: Double, bad: Bool)] = []
        let w = tuning.checkWindow / 2
        for p in pairs {
            let win = pairs.filter { abs($0.t - p.t) <= w }
            guard let c = BaroCheck.evaluate(times: win.map(\.t), reference: win.map(\.ref), barometer: win.map(\.baro),
                                             tuning: tuning, referenceNoise: noise) else { continue }
            verdict.append((p.t, c.isImplausible(tuning)))
        }
        guard !verdict.isEmpty else { return }
        var k = 0
        for i in baro.indices {
            while k + 1 < verdict.count, abs(verdict[k + 1].t - baro[i].t) <= abs(verdict[k].t - baro[i].t) { k += 1 }
            baro[i].usable = !verdict[k].bad
        }
    }
}

/// Ergebnis der Fusion einer Abfahrt (FUSION_PLAN 5.5): geglättete Bahn mit 25 Hz und Qualität.
nonisolated struct FusedRun: Hashable, Sendable {
    struct Sample: Hashable, Sendable {
        /// Sekunden ab `FusedRun.startDate`
        var t: Double
        /// ENU relativ zu `frame`, m
        var east: Double, north: Double, up: Double
        var vEast: Double, vNorth: Double, vUp: Double
        /// Lage Gerät → ENU
        var attitude: Quaternion
        /// 1σ je Achse, m
        var sigmaEast: Double, sigmaNorth: Double, sigmaUp: Double
        /// Körpertempo: horizontaler Geschwindigkeitsvektor über 2 s gemittelt, dann Betrag (m/s)
        var bodySpeed: Double
        /// Spezifische Kraft aus der IMU (gemittelt über den Ausgabeschritt, mit der geglätteten Lage nach
        /// ENU gedreht): quer zur Fahrtrichtung (positiv = links) und nach oben, m/s². Unabhängige Gegenprobe
        /// der Kurvenlage; nil ohne Rohdaten oder unter 0,5 m/s.
        var imuForceLateral: Double? = nil
        var imuForceUp: Double? = nil

        var horizontalSpeed: Double { (vEast * vEast + vNorth * vNorth).squareRoot() }
    }

    struct Quality: Hashable, Codable, Sendable {
        var gpsAccepted = 0
        var gpsRejected = 0
        var velocityAccepted = 0
        var velocityRejected = 0
        var zuptUpdates = 0
        /// Abstand der Scores bester/zweitbester Yaw-Hypothese (klein = unsicher)
        var yawScoreGap = 0.0
        /// Gefundene Startrichtung (Grad, ENU-Gier)
        var initialYawDeg = 0.0
        var medianHorizontalSigma = 0.0
        var attitudeUncertain = false
        /// Zeitpunkte (s ab Start), an denen das iPhone umgesteckt wurde
        var repositions: [Double] = []
        var attitudeSource: FusionTuning.AttitudeSource = .apple
        var imuRate = 0.0
        /// Rechenzeit, s
        var computeSeconds = 0.0
        /// Drehrate der Bahn / Drehrate des iPhones um die Senkrechte (`TurnSegmentation.bodyTurnRatio`)
        var bodyTurnRatio: Double?
        /// Alle erkannten Lagewechsel (s ab Start), auch die zusammengelegten; `repositions` sind nur die
        /// tatsächlich getrennt gerechneten Grenzen (KORREKTUR2 3). nil = ältere Ergebnisse.
        var detectedRepositions: [Double]?
        /// Anteil der Zeit, in der das Barometer zum GPS passte und genutzt wurde (KORREKTUR2 2.1).
        var baroUsable: Double?
        /// Wie oft der Notausgang (Messung trotz χ²-Ablehnung) griff, Position + Geschwindigkeit (KORREKTUR2 4.3).
        var gateEscapes: Int?
        /// Updates aus dem Geländemodell (KORREKTUR2 1.5).
        var groundUpdates: Int?
    }

    /// Version des Verfahrens; neue Version = Ergebnisse neu berechnen.
    /// 2: Start in Fahrt aus dem GPS, IMU-Querkraft je Messung, Verhältnis der Drehraten.
    /// 3: Kurze Teilstücke beim Umstecken werden dem Nachbarn zugeschlagen statt weggelassen.
    /// 4: Barometer nur, wenn es zum GPS passt; Höhe über Teilstücke weitergeführt; Geländemodell (KORREKTUR2).
    /// 5: Ausgabepunkte in gleichmäßigem Raster (vorher je nach Rundung der Zeitstempel 0–50 ms auseinander).
    static let algorithmVersion = 5

    var startDate: Date
    var frame: LocalFrame
    var samples: [Sample]
    var quality: Quality
    var algorithmVersion = FusedRun.algorithmVersion

    var endDate: Date { startDate.addingTimeInterval(samples.last?.t ?? 0) }

    func date(of s: Sample) -> Date { startDate.addingTimeInterval(s.t) }

    func coordinate(of s: Sample) -> (latitude: Double, longitude: Double, altitude: Double) {
        frame.geodetic(e: s.east, n: s.north, u: s.up)
    }

    /// Nur der Teil im Zeitraum (ohne den Rand für die Initialisierung).
    func trimmed(from: Date, to: Date) -> FusedRun {
        var r = self
        let a = from.timeIntervalSince(startDate), b = to.timeIntervalSince(startDate)
        r.samples = samples.filter { $0.t >= a && $0.t <= b }
        return r
    }
}
