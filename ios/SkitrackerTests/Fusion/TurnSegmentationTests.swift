import Foundation
import Testing
@testable import Skitracker

/// Schwunganalyse aus der fusionierten Bahn (FUSION_PLAN 6.2, Phase 4) gegen die Soll-Schwünge der Demo.
struct TurnSegmentationTests {
    struct TruthTurn { var start: Double, end: Double, left: Bool, lean: Double, radius: Double }

    private func load() async throws -> (TurnReport, [TruthTurn], Double, FusedRun) {
        let demo = try await FusionTests.loadDemo()
        let input = try #require(demo.input())
        let run = try #require(FusionEngine.fuse(input))
        let report = TurnSegmentation.analyze(run)
        let truth = demo.turns.map { o in
            func d(_ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
            return TruthTurn(start: d("t"), end: d("end"), left: o["dir"] as? String == "left", lean: d("lean"), radius: d("radius"))
        }
        return (report, truth, input.startDate.timeIntervalSince(demo.start), run)
    }

    @Test func turnsMatchTheTruth() async throws {
        let (report, truth, offset, _) = try await load()
        #expect(truth.count == 52)
        let first = try #require(truth.first), last = try #require(truth.last)
        // Schwünge im Bereich der Soll-Schwünge (die Demo zählt den letzten, auslaufenden Bogen nicht)
        let inside = report.turns.filter { $0.mid + offset > first.start && $0.mid + offset < last.end }
        #expect(inside.count == truth.count, "\(inside.count) statt \(truth.count) Schwünge")
        var worst = (duration: 0.0, radius: 0.0, lean: 0.0)
        for t in truth {
            let mid = (t.start + t.end) / 2
            let found = try #require(report.turns.min { abs($0.mid + offset - mid) < abs($1.mid + offset - mid) })
            #expect((found.direction == .left) == t.left)
            worst.duration = max(worst.duration, abs(found.duration - (t.end - t.start)))
            worst.radius = max(worst.radius, abs(found.radius - t.radius) / t.radius)
            worst.lean = max(worst.lean, abs(found.peakLean - t.lean))
        }
        print("Schwünge:", report.turns.count, "schlechteste Abweichung", worst)
        #expect(worst.duration <= 0.1, "Dauer \(worst.duration) s")
        #expect(worst.radius <= 0.15, "Radius \(worst.radius * 100) %")
        #expect(worst.lean <= 3, "Kurvenlage \(worst.lean)°")
    }

    @Test func symmetricRunIsBalanced() async throws {
        let (report, _, _, _) = try await load()
        #expect(abs(report.leanSymmetry ?? 99) < 2)
        #expect(abs(report.radiusSymmetry ?? 99) < 1.5)
        #expect(abs(report.durationSymmetry ?? 99) < 0.1)
        #expect(abs(report.leftCount - report.rightCount) <= 1)
        #expect((report.rhythm ?? 0) > 85)                 // gleichmäßige Schwünge
        #expect(report.strongShare > 0.8)                   // ≈ 49° Kurvenlage
        #expect(report.leanTrack.count > 1000)
    }

    @Test func crossCheckAndLoadsArePlausible() async throws {
        let (report, _, _, run) = try await load()
        let main = report.turns.dropFirst(2).dropLast(2)
        #expect(main.allSatisfy { !$0.uncertain })
        // Querkraft-Lage ≈ v·ω-Lage; Last ≈ 1/cos(49°) ≈ 1,5 g
        #expect(main.allSatisfy { abs($0.peakG - 1.5) < 0.25 })
        #expect(main.allSatisfy { $0.slope > 10 && $0.slope < 25 })   // 17°-Hang
        #expect(main.allSatisfy { $0.distance > 15 && $0.distance < 40 })
        // Karte: Einfärbung nach Kurvenlage
        let track = MapTrack.fused(run, lean: report.leanTrack, coloring: .lean)
        #expect(track.points.count > 100)
        let strongest = try #require(track.points.max { $0.speed < $1.speed })
        #expect(track.label(of: strongest).hasSuffix("°"))
        let one = try #require(report.turns.dropFirst(5).first)
        let highlighted = MapTrack.fused(run, lean: report.leanTrack, coloring: .lean,
                                         highlight: one.startSample...one.endSample)
        #expect((highlighted.highlight?.count ?? 0) < track.points.count / 10)
    }

    @Test func filtersBehave() {
        // Butterworth: Gleichanteil bleibt, hohe Frequenz fällt weg, keine Phasenverschiebung
        let dt = 0.04
        let x = (0..<500).map { i in 1 + sin(2 * .pi * 0.3 * Double(i) * dt) + 0.5 * sin(2 * .pi * 8 * Double(i) * dt) }
        let y = TurnSegmentation.filtfilt(x, cutoff: 1.5, dt: dt)
        for i in 100..<400 {
            let slow = 1 + sin(2 * .pi * 0.3 * Double(i) * dt)
            #expect(abs(y[i] - slow) < 0.05)
        }
        #expect(TurnSegmentation.boxMean([1, 2, 3, 4, 5], half: 1) == [1.5, 2, 3, 4, 4.5])
    }
}
