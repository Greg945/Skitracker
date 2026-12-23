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
        var worst = (duration: 0.0, radius: 0.0, lean: 0.0), bias = (radius: 0.0, lean: 0.0)
        for t in truth {
            let mid = (t.start + t.end) / 2
            let found = try #require(report.turns.min { abs($0.mid + offset - mid) < abs($1.mid + offset - mid) })
            #expect((found.direction == .left) == t.left)
            worst.duration = max(worst.duration, abs(found.duration - (t.end - t.start)))
            worst.radius = max(worst.radius, abs(found.radius - t.radius) / t.radius)
            worst.lean = max(worst.lean, abs(found.peakLean - t.lean))
            bias.radius += (found.radius - t.radius) / t.radius / Double(truth.count)
            bias.lean += (found.peakLean - t.lean) / Double(truth.count)
        }
        print("Schwünge:", report.turns.count, "schlechteste Abweichung", worst, "im Mittel", bias)
        // Seit den gleichmäßigen Ausgabepunkten (Verfahren 5) 0,043 s, 10 %, 1,8° (vorher 0,083 s, 16 %, 3,0°)
        #expect(worst.duration <= 0.06, "Dauer \(worst.duration) s")
        #expect(worst.radius <= 0.12, "Radius \(worst.radius * 100) %")
        #expect(worst.lean <= 2, "Kurvenlage \(worst.lean)°")
        // Glättungsverlust zurückgerechnet: im Mittel 1,9 % und −0,24° (vorher 4,7 % und −0,75°)
        #expect(abs(bias.radius) <= 0.03, "Radius im Mittel \(bias.radius * 100) %")
        #expect(abs(bias.lean) <= 0.4, "Kurvenlage im Mittel \(bias.lean)°")
    }

    /// Ausgabe im festen 25-Hz-Raster. Mit Zeitstempeln ab 1970 (Android) statt 2001 runden sie in der letzten
    /// Stelle anders; das Ergebnis muss trotzdem praktisch gleich sein (vorher 0,1° Unterschied).
    @Test func outputIsUniformAndIndependentOfTheTimeBase() async throws {
        var demo = try await FusionTests.loadDemo()
        let original = try #require(demo.input())
        let a = try #require(FusionEngine.fuse(original))
        for (s, next) in zip(a.samples, a.samples.dropFirst()) { #expect(abs(next.t - s.t - 0.04) < 1e-9) }
        let shift: TimeInterval = 978_307_200
        let from = demo.start + 20 + shift, to = demo.start + 140 + shift
        for i in demo.locations.indices { demo.locations[i].timestamp += shift }
        for i in demo.altitudes.indices { demo.altitudes[i].timestamp += shift }
        for i in demo.batches.indices { demo.batches[i].timestamp += shift }
        let input = try #require(FusionInput.make(locations: demo.locations, altitudes: demo.altitudes,
                                                  batches: demo.batches, from: from, to: to))
        let b = try #require(FusionEngine.fuse(input))
        let ta = TurnSegmentation.analyze(a).turns, tb = TurnSegmentation.analyze(b).turns
        #expect(ta.count == tb.count)
        let diffs = zip(ta, tb).map { abs($0.peakLean - $1.peakLean) }.sorted()
        let worst = diffs.last ?? 99, median = diffs[diffs.count / 2]
        print("Zeitbasis 2001/1970: Unterschied Kurvenlage je Schwung, größter", worst, "Median", median)
        // Gemessen 0,051° und 0,007°; ohne Raster 0,102° und 0,039°, beide Grenzen schlagen dort an
        #expect(worst < 0.08)
        #expect(median < 0.015)
    }

    /// Raster aus ungleichmäßigen Punkten: Kreisbahn wird getroffen, Lage nimmt bei q/−q den kurzen Weg.
    @Test func resampleInterpolatesOnTheTrack() {
        let r = 15.0, w = 1.0
        func sample(_ t: Double, flip: Bool) -> FusedRun.Sample {
            let k = flip ? -1.0 : 1.0
            return FusedRun.Sample(t: t, east: r * cos(w * t), north: r * sin(w * t), up: -t,
                                   vEast: -r * w * sin(w * t), vNorth: r * w * cos(w * t), vUp: -1,
                                   attitude: Quaternion(x: 0, y: 0, z: k * sin(w * t / 2), w: k * cos(w * t / 2)),
                                   sigmaEast: 1, sigmaNorth: 1, sigmaUp: 1, bodySpeed: 0)
        }
        var t = 0.0, input: [FusedRun.Sample] = [], i = 0
        while t < 4 { input.append(sample(t, flip: i % 3 == 0)); t += [0.05, 0.03, 0.002, 0.04][i % 4]; i += 1 }
        let out = FusionEngine.resample(input, rate: 25)
        #expect(out.count > 95)
        for (k, s) in out.enumerated() {
            #expect(abs(s.t - Double(k) * 0.04) < 1e-9)
            #expect(hypot(s.east - r * cos(w * s.t), s.north - r * sin(w * s.t)) < 1e-4)
            #expect(abs(s.horizontalSpeed - r * w) < 0.01)
            let d = s.attitude.z * sin(w * s.t / 2) + s.attitude.w * cos(w * s.t / 2)
            #expect(abs(abs(d) - 1) < 1e-6)
        }
        #expect(FusionEngine.resample([input[0]], rate: 25).count == 1)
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
        let strongest = try #require(track.points.indices.max { track.points[$0].speed < track.points[$1].speed })
        #expect(track.label(at: strongest).hasSuffix("°"))
        let one = try #require(report.turns.dropFirst(5).first)
        let highlighted = MapTrack.fused(run, lean: report.leanTrack, coloring: .lean,
                                         highlight: one.startSample...one.endSample)
        #expect((highlighted.highlight?.count ?? 0) < track.points.count / 10)
    }

    /// Halt mitten in einem Schwung, danach geht es im selben Schwung weiter (FUSION_PLAN 10,
    /// Nacharbeit 4): Der erste Schwung nach dem Halt beginnt beim Losfahren (Tempo ≥ 3 m/s), nicht beim
    /// letzten Nulldurchgang vor dem Halt, und kein „Schwung“ überspannt den Halt.
    @Test func firstTurnAfterAHaltStartsWhenMoving() throws {
        // Richtung ψ(s) = A·sin(2π s/λ): Krümmung κ = A·2π/λ·cos(2π s/λ), Nulldurchgänge bei s = λ/4 + k·λ/2
        let lambda = 30.0, amp = 1.0, dt = 0.04
        let tStop = 9.0, tGo = tStop + 3 + 4          // 9 s mit 10 m/s, 3 s bremsen, 4 s stehen
        func speed(_ t: Double) -> Double {
            switch t {
            case ..<tStop: 10
            case ..<(tStop + 3): 10 * (tStop + 3 - t) / 3
            case ..<tGo: 0
            case ..<(tGo + 4): 10 * (t - tGo) / 4
            default: 10
            }
        }
        var samples: [FusedRun.Sample] = []
        var sPath = 0.0, e = 0.0, n = 0.0
        for i in 0...Int(30 / dt) {
            let t = Double(i) * dt, v = speed(t)
            let psi = amp * sin(2 * .pi * sPath / lambda)
            samples.append(FusedRun.Sample(t: t, east: e, north: n, up: 0, vEast: v * sin(psi), vNorth: v * cos(psi), vUp: 0,
                                           attitude: Quaternion(x: 0, y: 0, z: 0, w: 1),
                                           sigmaEast: 1, sigmaNorth: 1, sigmaUp: 1, bodySpeed: v))
            sPath += v * dt; e += v * sin(psi) * dt; n += v * cos(psi) * dt
        }
        // Halt bei s = 105 m = 3,5 λ (Mitte eines Schwungs)
        let run = FusedRun(startDate: .now, frame: LocalFrame(latitude: 47, longitude: 10.3, altitude: 2000),
                           samples: samples, quality: FusedRun.Quality())
        let report = TurnSegmentation.analyze(run)
        #expect(!report.turns.contains { $0.start < tStop + 3 && $0.end > tGo }, "Schwung über den Halt")
        let before = try #require(report.turns.last { $0.end <= tStop + 3 })
        let first = try #require(report.turns.first { $0.start >= tStop + 1 })
        #expect(first.direction == before.direction)        // derselbe Schwung geht weiter
        // Soll: ab 3 m/s (1,2 s nach dem Losfahren) bis zum Nulldurchgang 7,5 m weiter (s = 1,25 τ² → τ = 2,45 s)
        let expected = (7.5 / 1.25).squareRoot() - 1.2
        #expect(abs(first.start - (tGo + 1.2)) <= 0.2, "Beginn \(first.start - tGo) s nach dem Losfahren")
        #expect(abs(first.duration - expected) <= 0.2, "Dauer \(first.duration) s statt \(expected) s")
    }

    /// Der Glättungsverlust bei Schwungfrequenz (0,5 Hz) ist fast weg, Rauschen bei 8 Hz bleibt gedämpft.
    @Test func restoredSmoothingKeepsThePeak() {
        let dt = 0.04
        func amplitude(_ hz: Double, _ smooth: ([Double]) -> [Double]) -> Double {
            smooth((0..<1000).map { sin(2 * .pi * hz * Double($0) * dt) })[300..<700].map(abs).max() ?? 0
        }
        let plain = { (x: [Double]) in TurnSegmentation.boxMean(x, half: 4) }
        let restored = { (x: [Double]) in TurnSegmentation.restored(x, smooth: plain) }
        #expect(amplitude(0.5, plain) < 0.96)
        #expect(amplitude(0.5, restored) > 0.995)
        #expect(amplitude(8) { TurnSegmentation.lowPass($0, cutoff: 1.5, dt: dt) } < 0.01)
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
