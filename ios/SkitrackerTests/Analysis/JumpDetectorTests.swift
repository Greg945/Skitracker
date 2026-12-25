import Foundation
import Testing
@testable import Skitracker

/// Sprünge an künstlichen Verläufen, so unruhig wie in echten Aufnahmen (iPhone in der Tasche), bei allen Messraten der Profile.
struct JumpDetectorTests {
    private func jumps(rate: Double, seconds: Double = 6, g: (Double) -> Double) -> [Double] {
        var detector = JumpDetector()
        return (0..<Int(seconds * rate)).compactMap { i in
            let t = Double(i) / rate
            return detector.add(time: 5000 + t, g: g(t))
        }
    }

    /// Unruhe auf dem Schnee: rüttelt um 1 g.
    private func chatter(_ t: Double) -> Double { 1 + 0.35 * sin(t * 47) + 0.25 * sin(t * 83) }

    @Test(arguments: [25.0, 50, 100])
    func findsAJumpThatIsNeverQuiteWeightless(rate: Double) {
        // 0,5 s in der Luft bei 0,2–0,45 g: Die alte Regel (durchgehend unter 0,35 g) fand hier nichts.
        let found = jumps(rate: rate) { t in
            switch t {
            case 2..<2.5: 0.32 + 0.12 * sin(t * 40)
            case 2.5..<2.65: 2.6
            default: chatter(t)
            }
        }
        #expect(found.count == 1)
        #expect(abs((found.first ?? 0) - 0.5) <= 0.09)
    }

    @Test(arguments: [25.0, 50, 100])
    func oneSpikeInTheAirDoesNotSplitTheJump(rate: Double) {
        let spike = Int((2.3 * rate).rounded())
        let found = jumps(rate: rate) { t in
            if Int((t * rate).rounded()) == spike { return 1.3 }
            return (2..<2.6).contains(t) ? 0.2 : (2.6..<2.75).contains(t) ? 2.2 : 1
        }
        #expect(found.count == 1)
        #expect(abs((found.first ?? 0) - 0.6) <= 0.09)
    }

    @Test(arguments: [25.0, 50, 100])
    func runningAndBumpsAreNoJumps(rate: Double) {
        // Laufen: 0,17 s Flug, dann ein kräftiger Schritt
        #expect(jumps(rate: rate) { t in t.truncatingRemainder(dividingBy: 0.36) < 0.17 ? 0.25 : 1.8 }.isEmpty)
        // Rütteln auf harter Piste
        #expect(jumps(rate: rate, g: chatter).isEmpty)
        // Entlasten beim Schwung: leichter, aber nie in der Luft
        #expect(jumps(rate: rate) { t in 1 + 0.5 * sin(t * 2 * .pi / 1.4) }.isEmpty)
    }

    @Test func noLandingOrTooLongIsNoJump() {
        #expect(jumps(rate: 50) { (2..<2.5).contains($0) ? 0.2 : 1 }.isEmpty)
        #expect(jumps(rate: 50, seconds: 9) { (2..<6.5).contains($0) ? 0.05 : (6.5..<6.7).contains($0) ? 5 : 1 }.isEmpty)
    }

    @Test func sensorPauseIsNoJump() {
        var detector = JumpDetector()
        var found: [Double] = []
        for i in 0..<5 { if let a = detector.add(time: Double(i) * 0.04, g: 0.2) { found.append(a) } }
        for i in 0..<20 { if let a = detector.add(time: 1 + Double(i) * 0.04, g: 2) { found.append(a) } }
        #expect(found.isEmpty)
    }

    @Test func twoJumpsInARow() {
        let found = jumps(rate: 50) { t in
            (1..<1.4).contains(t) || (2..<2.7).contains(t) ? 0.2 : (1.4..<1.55).contains(t) || (2.7..<2.85).contains(t) ? 2.5 : 1
        }
        #expect(found.count == 2)
    }
}
