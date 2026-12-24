import Foundation
import simd
import Testing
@testable import Skitracker

/// Kurvenlage und Radius live, zeitgleich aus Drehrate und Doppler-Tempo (FUSION_PLAN 6.1, Phase 2).
struct LiveLeanTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Kreisfahrt v = 15 m/s, r = 20 m: Kurvenlage atan(v²/(r·g)) ≈ 48,9°, Radius 20 m.
    @Test func circleGivesLeanAndRadius() throws {
        let v = 15.0, r = 20.0, w = v / r
        var engine = TrackingEngine()
        var extractor = MotionFeatureExtractor()
        let center = GeoPoint(latitude: 47, longitude: 10.3)
        var points: [TrackPoint] = []
        let rate = 50.0
        var nextFix = 0.0
        for i in 0...Int(30 * rate) {
            let t = Double(i) / rate
            // Handy flach, dreht gegen den Uhrzeigersinn (Linkskurve) mit ω um die Senkrechte
            let sample = MotionSample(time: t, userAcceleration: Vector3(x: 0, y: v * w / 9.81, z: 0),
                                      gravity: Vector3(x: 0, y: 0, z: -1), rotationRate: Vector3(x: 0, y: 0, z: w))
            if let f = extractor.add(sample) {
                engine.process(.motion(MotionReading(timestamp: t0 + t, features: f)))
            }
            if t >= nextFix {
                nextFix += 1
                let angle = w * t
                let north = r * sin(angle), east = r * (1 - cos(angle))
                let coordinate = GeoPoint(latitude: center.latitude + north / 111_195,
                                          longitude: center.longitude + east / (111_195 * cos(center.latitude * .pi / 180)))
                let course = (90 - angle * 180 / .pi).truncatingRemainder(dividingBy: 360)
                if let p = engine.process(.location(LocationReading(
                    timestamp: t0 + t, coordinate: coordinate, altitude: 2000, horizontalAccuracy: 4,
                    verticalAccuracy: 4, speed: v, speedAccuracy: 0.3, course: course))) { points.append(p) }
            }
        }
        let withLean = points.dropFirst(3).compactMap(\.motion)
        #expect(withLean.count >= 20)
        let expected = atan(v * v / (r * 9.81)) * 180 / .pi
        for m in withLean {
            let lean = try #require(m.lean)
            #expect(abs(lean - expected) < 2, "Kurvenlage \(lean)° statt \(expected)°")
            #expect(lean > 0)                                         // Linkskurve
            let radius = try #require(m.radius)
            #expect(abs(radius - r) / r < 0.1, "Radius \(radius) m")
            #expect(abs((m.meanYawRate ?? 0) - w) < 0.05)
        }
        var live = LiveTechnique()
        for p in points { live.add(p) }
        #expect(abs((live.currentLean ?? 0) - expected) < 2)
        #expect(abs((live.currentRadius ?? 0) - r) < 2)
    }

    /// Kreis wie oben, aber der Oberkörper (das iPhone) dreht nur 35 % mit (FUSION_PLAN 10, Nacharbeit 2):
    /// Das Verhältnis aus einer fusionierten Bahn (`TurnSegmentation.bodyTurnRatio`) gleicht die Live-Kurvenlage
    /// aus, danach liegt sie ± 5° an der Wahrheit; ohne Ausgleich ist sie viel zu klein.
    @Test func partialBodyRotationIsCorrectedByTheFusedRatio() throws {
        let v = 15.0, r = 20.0, w = v / r, share = 0.35
        let expected = atan(v * v / (r * 9.81)) * 180 / .pi

        // 1. Verhältnis aus einer „fusionierten“ Kreisfahrt (25 Hz) und den IMU-Daten (100 Hz)
        var samples: [FusedRun.Sample] = []
        for i in 0...(30 * 25) {
            let t = Double(i) / 25, a = w * t
            samples.append(FusedRun.Sample(t: t, east: r * (1 - cos(a)), north: r * sin(a), up: 0,
                                           vEast: v * sin(a), vNorth: v * cos(a), vUp: 0,
                                           attitude: Quaternion(x: 0, y: 0, z: 0, w: 1),
                                           sigmaEast: 1, sigmaNorth: 1, sigmaUp: 1, bodySpeed: v))
        }
        let run = FusedRun(startDate: t0, frame: LocalFrame(latitude: 47, longitude: 10.3, altitude: 2000),
                           samples: samples, quality: FusedRun.Quality())
        let imu = (0...(30 * 100)).map { i -> FusionInput.Imu in
            let t = Double(i) / 100
            return FusionInput.Imu(t: t, f: SIMD3(0, 0, 9.81), w: SIMD3(0, 0, share * w),
                                   q: SO3.quaternion(SO3.rotZ(share * w * t)))
        }
        let ratio = try #require(TurnSegmentation.bodyTurnRatio(run, imu: imu))
        #expect(abs(ratio - 1 / share) < 0.15, "Verhältnis \(ratio)")

        // 2. Live: Gyroskop misst nur 35 % der Drehung
        func liveLeans(ratio: Double?) -> [Double] {
            var engine = TrackingEngine()
            if let ratio { engine.addBodyTurnRatio(ratio) }
            var extractor = MotionFeatureExtractor()
            let center = GeoPoint(latitude: 47, longitude: 10.3)
            var leans: [Double] = []
            var nextFix = 0.0
            for i in 0...Int(30 * 50.0) {
                let t = Double(i) / 50
                let sample = MotionSample(time: t, userAcceleration: Vector3(x: 0, y: v * w / 9.81, z: 0),
                                          gravity: Vector3(x: 0, y: 0, z: -1), rotationRate: Vector3(x: 0, y: 0, z: share * w))
                if let f = extractor.add(sample) {
                    engine.process(.motion(MotionReading(timestamp: t0 + t, features: f)))
                }
                if t >= nextFix {
                    nextFix += 1
                    let angle = w * t
                    let coordinate = GeoPoint(latitude: center.latitude + r * sin(angle) / 111_195,
                                              longitude: center.longitude + r * (1 - cos(angle)) / (111_195 * cos(center.latitude * .pi / 180)))
                    if let p = engine.process(.location(LocationReading(
                        timestamp: t0 + t, coordinate: coordinate, altitude: 2000, horizontalAccuracy: 4,
                        verticalAccuracy: 4, speed: v, speedAccuracy: 0.3, course: (90 - angle * 180 / .pi)))),
                       let lean = p.motion?.lean, t > 3 { leans.append(lean) }
                }
            }
            return leans
        }
        let corrected = liveLeans(ratio: ratio)
        #expect(corrected.count >= 20)
        for lean in corrected { #expect(abs(lean - expected) <= 5, "Kurvenlage \(lean)° statt \(expected)°") }
        let raw = liveLeans(ratio: nil)
        #expect(raw.allSatisfy { expected - $0 > 15 }, "ohne Ausgleich zu klein")
    }

    @Test func bodyTurnRatioIsLimitedAndStartsAtOne() {
        var engine = TrackingEngine()
        #expect(engine.bodyTurnRatio == 1)
        engine.addBodyTurnRatio(9)
        #expect(engine.bodyTurnRatio == 4)
        engine.addBodyTurnRatio(0.5)
        engine.addBodyTurnRatio(0.4)
        #expect(engine.bodyTurnRatio == 1)          // Median 0,5 → Untergrenze
        // gespeicherter Zustand ohne das Feld (alte Version) bleibt lesbar
        let data = try! JSONEncoder().encode(TrackingEngine())
        var json = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "bodyTurnRatios")
        let old = try! JSONDecoder().decode(TrackingEngine.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.bodyTurnRatio == 1)
    }

    /// Das Tempo zählt zum Zeitpunkt der Drehung, nicht das geglättete Tempo des Punktes.
    @Test func leanUsesSpeedAtThePeak() throws {
        var engine = TrackingEngine()
        func fix(_ s: Double, speed: Double) -> SensorEvent {
            .location(LocationReading(timestamp: t0 + s, coordinate: GeoPoint(latitude: 47, longitude: 10.3 + s * 1.58e-4),   // 12 m/s, passt zum Tempo
                                      altitude: 2000, horizontalAccuracy: 4, verticalAccuracy: 4,
                                      speed: speed, speedAccuracy: 0.3, course: 90))
        }
        engine.process(fix(0, speed: 10))
        // Spitze 0,9 s vor dem Ende des Zeitraums, also bei t = 0,1 s: Tempo 10 + 0,1 · 4 = 10,4 m/s
        engine.process(.motion(MotionReading(timestamp: t0 + 1, peakAcceleration: 0, vibration: 0, rotation: 0.5,
                                             sampleCount: 50, yawRate: -0.5, turnSwitches: 0, maxG: 1.2, minG: 0.9,
                                             airtime: 0, meanYawRate: -0.4, yawAngle: -0.4, peakAge: 0.9)))
        let point = engine.process(fix(1, speed: 14))
        let p = try #require(point)
        let lean = try #require(p.motion?.lean)
        let expected = atan(10.4 * 0.5 / 9.81) * 180 / .pi
        #expect(abs(abs(lean) - expected) < 0.5, "\(lean)")
        #expect(lean < 0)                                               // Rechtskurve
        #expect(abs((p.motion?.radius ?? 0) - 20.8) < 0.5)
        #expect(MotionTechnique.lean(of: p) == lean)
    }

    @Test func slowOrStraightHasNoLeanOrRadius() {
        let tuning = MotionTuning.standard
        #expect(PointMotion.lean(speed: 2, yawRate: 1, tuning: tuning) == nil)
        let straight = PointMotion.lean(speed: 15, yawRate: 0.01, tuning: tuning)
        #expect(straight?.radius == nil)                                // 1500 m: geradeaus
        #expect(abs(straight?.lean ?? 99) < 1)
    }

    @Test func motionRoundTripAndOlderVersionsReadable() throws {
        var m = PointMotion(yawRate: 0.6, turnSwitches: 1, maxG: 1.5, airtime: 0)
        m.lean = 42.5
        m.radius = 18
        m.meanYawRate = 0.4
        let p = TrackPoint(timestamp: t0, coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2000,
                           speed: 12, horizontalAccuracy: 4, motion: m)
        let data = TrackPointCodec.encode([p])
        #expect(data.first == TrackPointCodec.motionVersion)
        #expect(data.count == 1 + TrackPointCodec.bytesPerMotionPoint)
        let back = try #require(TrackPointCodec.decode(data).first?.motion)
        #expect(abs((back.lean ?? 0) - 42.5) < 1e-4 && abs((back.radius ?? 0) - 18) < 1e-4)

        // Version 2 von Hand (ohne die neuen Felder)
        var v2 = Data([2])
        func put<T: BitwiseCopyable>(_ x: T) { withUnsafeBytes(of: x) { v2.append(contentsOf: $0) } }
        put(t0.timeIntervalSinceReferenceDate); put(47.0); put(10.3)
        put(Float(2000)); put(Float(12)); put(Float(4))
        put(Float(0.6)); put(Float(1)); put(Float(1.5)); put(Float(0))
        let old = try #require(TrackPointCodec.decode(v2).first)
        #expect(old.motion?.yawRate ?? 0 > 0.59)
        #expect(old.motion?.lean == nil)
        // alte Punkte: Kurvenlage wie früher aus Spitze × Tempo
        #expect(abs((MotionTechnique.lean(of: old) ?? 0) - atan(12 * 0.6 / 9.81) * 180 / .pi) < 0.1)
    }
}
