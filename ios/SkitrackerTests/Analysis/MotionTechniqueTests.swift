import Foundation
import Testing
@testable import Skitracker

/// Technik aus den Bewegungssensoren: Kurven, Aufkantwinkel, Sprünge (künstliche Messungen).
struct MotionTechniqueTests {
    /// iPhone schräg in der Tasche: Schwerkraft zeigt nicht entlang einer Geräteachse.
    static let gravity = Vector3(x: 0.3, y: -0.8, z: 0.52) * (1 / Vector3(x: 0.3, y: -0.8, z: 0.52).length)

    /// 25-Hz-Messungen: Drehung um die Senkrechte `yaw(t)` (rad/s, positiv = links),
    /// Gesamtbeschleunigung `g(t)` in g.
    static func samples(seconds: Double, yaw: (Double) -> Double, g: (Double) -> Double = { _ in 1 }) -> [MotionSample] {
        stride(from: 0.0, to: seconds, by: 0.04).map { t in
            let up = gravity * -1
            let total = g(t)
            return MotionSample(time: 1000 + t,
                                userAcceleration: gravity * (total - 1),
                                gravity: gravity,
                                rotationRate: up * yaw(t))
        }
    }

    static func extract(_ samples: [MotionSample]) -> [MotionReading.Features] {
        var x = MotionFeatureExtractor()
        return samples.compactMap { x.add($0) }
    }

    @Test func countsTurnSwitchesIndependentOfPhoneOrientation() {
        // 10 s Schwünge, alle 1,5 s ein Wechsel, Drehrate ±1,2 rad/s
        let readings = Self.extract(Self.samples(seconds: 10.5) { t in 1.2 * sin(t * .pi / 1.5) })
        let switches = readings.reduce(0) { $0 + $1.turnSwitches }
        #expect((5...7).contains(switches))
        #expect(readings.map { abs($0.yawRate) }.max()! > 0.9)
    }

    @Test func leftTurnHasPositiveYaw() {
        let readings = Self.extract(Self.samples(seconds: 2.1) { _ in 0.8 })
        #expect(readings.allSatisfy { $0.yawRate > 0.5 })
        #expect(readings.allSatisfy { $0.turnSwitches == 0 })
    }

    @Test func detectsJumpFromFreefall() {
        // 0,6 s in der Luft (≈ 0 g), Landung mit 2,5 g
        let readings = Self.extract(Self.samples(seconds: 3.1, yaw: { _ in 0 }, g: { t in
            (1.0..<1.6).contains(t) ? 0.05 : (1.6..<1.8).contains(t) ? 2.5 : 1
        }))
        let air = readings.map(\.airtime).max()!
        #expect(abs(air - 0.6) < 0.08)
        #expect(readings.map(\.maxG).max()! > 1.8)
    }

    @Test func bumpIsNotAJump() {
        let readings = Self.extract(Self.samples(seconds: 2.1, yaw: { _ in 0 }, g: { t in
            (1.0..<1.12).contains(t) ? 0.1 : 1
        }))
        #expect(readings.allSatisfy { $0.airtime == 0 })
    }

    private func points(_ motions: [PointMotion?], speed: Double = 15) -> [TrackPoint] {
        motions.enumerated().map { i, m in
            TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(i)),
                       coordinate: GeoPoint(latitude: 47, longitude: 10.3 + Double(i) * 1e-4),
                       altitude: 2000 - Double(i), speed: speed, horizontalAccuracy: 5, motion: m)
        }
    }

    @Test func leanAngleFromSpeedAndYawRate() {
        // 15 m/s und 0,654 rad/s → a = 9,81 m/s² → 45°
        let p = points([PointMotion(yawRate: 0.654)])[0]
        let lean = MotionTechnique.lean(of: p)!
        #expect(abs(lean - 45) < 0.5)
        // Rechtskurve: negatives Vorzeichen
        #expect(MotionTechnique.lean(of: points([PointMotion(yawRate: -0.654)])[0])! < -44)
        // Zu langsam: keine Schätzung
        #expect(MotionTechnique.lean(of: points([PointMotion(yawRate: 0.654)], speed: 2)[0]) == nil)
    }

    @Test func analyzesTurnsAndJumps() {
        var motions: [PointMotion?] = []
        for i in 0..<20 {
            // Abwechselnd links (40°) und rechts (25°), je 2 Punkte
            let left = (i / 2) % 2 == 0
            motions.append(PointMotion(yawRate: left ? 0.55 : -0.30, turnSwitches: i % 2 == 0 && i > 0 ? 1 : 0,
                                       maxG: 1.4, airtime: i == 7 ? 0.8 : 0))
        }
        let t = MotionTechnique.analyze(points(motions)[...])!
        #expect(t.turns >= 10)
        #expect(t.maxLean > 38 && t.maxLean < 42)
        #expect(t.leftLean! > t.rightLean!)
        #expect(t.sideBalance! > 10)
        #expect(t.carvingShare > 0.4 && t.carvingShare < 0.6)
        #expect(t.jumps.count == 1)
        #expect(abs(t.longestJump!.height - 9.81 * 0.64 / 8) < 0.01)
        #expect(abs(t.maxG - 1.4) < 0.001)
    }

    @Test func noMotionDataGivesNil() {
        #expect(MotionTechnique.analyze(points(Array(repeating: nil, count: 30))[...]) == nil)
    }

    @Test func engineAttachesMotionToNextPoint() {
        var engine = TrackingEngine()
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func location(_ s: Double) -> SensorEvent {
            .location(LocationReading(timestamp: t0 + s, coordinate: GeoPoint(latitude: 47, longitude: 10.3 + s * 1e-4),
                                      altitude: 2000, horizontalAccuracy: 5, verticalAccuracy: 5,
                                      speed: 10, speedAccuracy: 0.5, course: 90))
        }
        func motion(_ s: Double, yaw: Double, air: Double = 0) -> SensorEvent {
            .motion(MotionReading(timestamp: t0 + s, peakAcceleration: 0.5, vibration: 0.1, rotation: 1,
                                  sampleCount: 25, yawRate: yaw, turnSwitches: 1, maxG: 1.3, minG: 0.2, airtime: air))
        }
        engine.process(location(0))
        engine.process(motion(0.5, yaw: 0.4))
        engine.process(motion(0.9, yaw: -0.7, air: 0.4))
        let p = engine.process(location(1))
        #expect(p?.motion?.yawRate == -0.7)
        #expect(p?.motion?.turnSwitches == 2)
        #expect(p?.motion?.airtime == 0.4)
        #expect(engine.process(location(2))?.motion == nil)
    }
}
