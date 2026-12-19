import Foundation
import simd
import Testing
@testable import Skitracker

/// Sensorfusion (FUSION_PLAN 5, Phase 3) gegen die synthetische Abfahrt mit bekannter Wahrheit
/// (`ischgl_fusion_demo`, erzeugt mit `Tools/imu_sim.py`, Seed 1).
struct FusionTests {
    // MARK: Hilfen

    struct TruthPose {
        var t: Double, lat: Double, lon: Double, alt: Double, vE: Double, vN: Double
        var roll: Double, pitch: Double, yaw: Double
    }

    struct Demo {
        var log: ReplayLog
        var poses: [TruthPose]
        var turns: [[String: Any]]
        var locations: [LocationReading] = []
        var altitudes: [AltitudeReading] = []
        var batches: [ImuBatch] = []

        var start: Date { log.header.startDate }

        func truth(at t: Double) -> TruthPose {
            let i = min(max(Int((t * 10).rounded(.down)), 0), poses.count - 2)
            let a = poses[i], b = poses[i + 1]
            let f = (t - a.t) / (b.t - a.t)
            func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * f }
            return TruthPose(t: t, lat: l(a.lat, b.lat), lon: l(a.lon, b.lon), alt: l(a.alt, b.alt), vE: l(a.vE, b.vE),
                             vN: l(a.vN, b.vN), roll: l(a.roll, b.roll), pitch: l(a.pitch, b.pitch), yaw: a.yaw)
        }

        func input(tuning: FusionTuning = .standard, every k: Int = 1) -> FusionInput? {
            let thinned = k == 1 ? batches : batches.map { b in
                var c = b
                c.samples = stride(from: 0, to: b.samples.count, by: k).map { b.samples[$0] }
                return c
            }
            // Abfahrt laut Wahrheit 20–140 s
            return FusionInput.make(locations: locations, altitudes: altitudes, batches: thinned,
                                    from: start + 20, to: start + 140, tuning: tuning)
        }
    }

    static func loadDemo() async throws -> Demo {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_fusion_demo.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let text = try String(contentsOf: item.url, encoding: .utf8)
        var poses: [TruthPose] = [], turns: [[String: Any]] = []
        for line in text.split(separator: "\n") {
            guard line.contains("\"truth"),
                  let o = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            func d(_ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
            if o["type"] as? String == "truthPose" {
                poses.append(TruthPose(t: d("t"), lat: d("lat"), lon: d("lon"), alt: d("alt"), vE: d("vE"), vN: d("vN"),
                                       roll: d("roll"), pitch: d("pitch"), yaw: d("yaw")))
            } else if o["type"] as? String == "truthTurn" {
                turns.append(o)
            }
        }
        var demo = Demo(log: log, poses: poses, turns: turns)
        for e in log.entries {
            switch e.event {
            case .location(let r): demo.locations.append(r)
            case .altitude(let r): demo.altitudes.append(r)
            case .imu(let b): demo.batches.append(b)
            default: break
            }
        }
        return demo
    }

    struct Errors {
        var horizontalRMS = 0.0, horizontalMax = 0.0, outageMax = 0.0, speedRMS = 0.0
        var tiltMax = 0.0, yawMax = 0.0
    }

    static func errors(_ run: FusedRun, demo: Demo, input: FusionInput) -> Errors {
        let offset = input.startDate.timeIntervalSince(demo.start)
        var h: [Double] = [], outage: [Double] = [], speed: [Double] = [], tilt: [Double] = [], yaw: [Double] = []
        for s in run.samples {
            let t = s.t + offset
            guard t >= 5, t <= 148 else { continue }
            let tr = demo.truth(at: t)
            let p = run.frame.enu(latitude: tr.lat, longitude: tr.lon, altitude: tr.alt)
            let e = ((s.east - p.e) * (s.east - p.e) + (s.north - p.n) * (s.north - p.n)).squareRoot()
            if t >= 70, t <= 80 { outage.append(e) } else { h.append(e) }
            speed.append(abs(s.horizontalSpeed - (tr.vE * tr.vE + tr.vN * tr.vN).squareRoot()))
            let a = SO3.euler(SO3.matrix(s.attitude))
            tilt.append(max(abs(a.roll * 180 / .pi - tr.roll), abs(a.pitch * 180 / .pi - tr.pitch)))
            var dy = abs(a.yaw * 180 / .pi - tr.yaw).truncatingRemainder(dividingBy: 360)
            if dy > 180 { dy = 360 - dy }
            yaw.append(dy)
        }
        func rms(_ v: [Double]) -> Double { (v.reduce(0) { $0 + $1 * $1 } / Double(max(v.count, 1))).squareRoot() }
        return Errors(horizontalRMS: rms(h), horizontalMax: h.max() ?? .infinity, outageMax: outage.max() ?? .infinity,
                      speedRMS: rms(speed), tiltMax: tilt.max() ?? .infinity, yawMax: yaw.max() ?? .infinity)
    }

    // MARK: Gesamtergebnis

    /// Schwellen aus FUSION_PLAN Phase 3.
    @Test func demoRunMeetsAccuracyTargets() async throws {
        let demo = try await Self.loadDemo()
        let input = try #require(demo.input())
        #expect(input.convention == .deviceToReference)
        let clock = ContinuousClock()
        var result: FusedRun?
        let elapsed = clock.measure { result = FusionEngine.fuse(input) }
        let run = try #require(result)
        let e = Self.errors(run, demo: demo, input: input)
        print("Fusion Demo:", e, run.quality, "Rechenzeit", elapsed)
        #expect(e.horizontalRMS <= 3, "horizontal RMS \(e.horizontalRMS)")
        #expect(e.horizontalMax <= 5, "horizontal max \(e.horizontalMax)")
        #expect(e.outageMax <= 3, "10-s-Ausfall max \(e.outageMax)")
        #expect(e.speedRMS <= 0.2, "Tempo RMS \(e.speedRMS)")
        #expect(e.tiltMax <= 2, "Roll/Pitch max \(e.tiltMax)")
        #expect(e.yawMax <= 5, "Yaw max \(e.yawMax)")
        // Ausreißer bei 40 s und 95 s abgelehnt
        #expect(run.quality.gpsRejected >= 2)
        #expect(!run.quality.attitudeUncertain)
        #expect(run.quality.medianHorizontalSigma > 0)
        // Ausgabe mit 25 Hz
        let dt = (run.samples.last!.t - run.samples.first!.t) / Double(run.samples.count - 1)
        #expect(abs(dt - 0.04) < 0.005)
        // Yaw-Suche: Apples Referenz ist um 1,1 rad (63°) gedreht → richtige Hypothese ≈ 297° (± 30°)
        var d = abs(run.quality.initialYawDeg - 297).truncatingRemainder(dividingBy: 360)
        if d > 180 { d = 360 - d }
        #expect(d <= 30, "Startrichtung \(run.quality.initialYawDeg)°")
    }

    /// Variante A (Apple-Lage) gegen B (Gyroskop trapezförmig) bei 100 Hz. Je Test höchstens zwei
    /// Fusionen, damit kein Test am iPhone lange rechnet.
    @Test func appleAttitudeIsAtLeastAsGoodAsGyro() async throws {
        let demo = try await Self.loadDemo()
        let a = try Self.variant(.apple, every: 1, demo: demo)
        let b = try Self.variant(.gyro, every: 1, demo: demo)
        print("Varianten A100:", a, "B100:", b)
        #expect(a.horizontalRMS <= b.horizontalRMS + 0.3)
        #expect(a.tiltMax <= b.tiltMax + 0.5)
        #expect(FusionTuning.standard.attitudeSource == .apple)
    }

    /// Apple-Lage reicht auch mit 50 Hz.
    @Test func appleAttitudeAt50HzMeetsTarget() async throws {
        let demo = try await Self.loadDemo()
        let a50 = try Self.variant(.apple, every: 2, demo: demo)
        print("Variante A50:", a50)
        #expect(a50.horizontalRMS <= 3)
    }

    static func variant(_ source: FusionTuning.AttitudeSource, every k: Int, demo: Demo) throws -> Errors {
        var t = FusionTuning()
        t.attitudeSource = source
        let input = try #require(demo.input(tuning: t, every: k))
        let run = try #require(FusionEngine.fuse(input, tuning: t))
        return errors(run, demo: demo, input: input)
    }

    /// Notausgang: Springt das GPS dauerhaft weg, nimmt der Filter es nach 5 Ablehnungen trotzdem an.
    @Test func persistentGpsJumpIsEventuallyAccepted() async throws {
        let demo = try await Self.loadDemo()
        var input = try #require(demo.input())
        for i in input.gnss.indices where input.gnss[i].t > 120 { input.gnss[i].position.x += 80 }
        let run = try #require(FusionEngine.fuse(input))
        #expect(run.quality.gpsRejected >= 5)
        let last = try #require(input.gnss.last)
        let end = try #require(run.samples.last)
        #expect(abs(end.east - last.position.x) < 15, "Ende \(end.east) gegen GPS \(last.position.x)")
    }

    // MARK: Bausteine

    @Test func rotationsAndFrames() {
        let phi = SIMD3(0.3, -0.2, 1.1)
        let R = SO3.exp(phi)
        #expect(simd_length(SO3.log(R) - phi) < 1e-9)
        #expect(simd_length(SO3.matrix(SO3.quaternion(R)) * SIMD3(1, 2, 3) - R * SIMD3(1, 2, 3)) < 1e-9)
        let e = SO3.euler(SO3.rotZ(0.4) * SO3.exp(SIMD3(0.1, 0, 0)))
        #expect(abs(e.yaw - 0.4) < 1e-9 && abs(e.roll - 0.1) < 1e-9)
        let frame = LocalFrame(latitude: 46.97, longitude: 10.3, altitude: 2500)
        let enu = frame.enu(latitude: 46.98, longitude: 10.31, altitude: 2400)
        let back = frame.geodetic(e: enu.e, n: enu.n, u: enu.u)
        #expect(abs(back.latitude - 46.98) < 1e-9 && abs(back.longitude - 10.31) < 1e-9 && abs(back.altitude - 2400) < 1e-4)
        #expect(abs(enu.n - 1112) < 5)
        // Matrizen
        let A = Matrix(rows: 2, cols: 2, data: [4, 1, 1, 3])
        let inv = try! #require(A.inverse)
        #expect(abs((A * inv)[0, 0] - 1) < 1e-12 && abs((A * inv)[0, 1]) < 1e-12)
        let x = try! #require(Matrix.solveSPD(A, Matrix(rows: 2, cols: 1, data: [1, 2])))
        #expect(abs(4 * x.data[0] + x.data[1] - 1) < 1e-12)
    }

    /// Prädiktion im Stand: spezifische Kraft = −Schwere, keine Drehung → kaum Drift.
    @Test func standstillPredictionDoesNotDrift() {
        let g = 9.806
        var f = Eskf(gravity: g, tuning: .standard)
        let dt = 0.01
        for _ in 0..<1000 {
            let dv = SIMD3(0, 0, g) * dt
            f.predict(dtheta: .zero, dv: dv, dp: 0.5 * dv * dt, dt: dt)
        }
        #expect(simd_length(f.p) < 1e-6)
        #expect(f.P[0, 0] > 0)                    // Unsicherheit wächst
        // ein GPS-Update zieht die Position und senkt die Unsicherheit
        let before = f.P[0, 0]
        let r = f.update(innovation: [2, 0, 0], H: Eskf.hPosition, noise: .diagonal([4, 4, 9]), gate: true)
        #expect(r.dx != nil)
        #expect(f.p.x > 0 && f.p.x < 2)
        #expect(f.P[0, 0] < before)
        // weit daneben: abgelehnt
        let far = f.update(innovation: [500, 0, 0], H: Eskf.hPosition, noise: .diagonal([4, 4, 9]), gate: true)
        #expect(far.dx == nil)
    }

    /// RTS an einem 1D-Spielzeug gegen die geschlossene Lösung: x1 = x0 + w (Var 1), z = x1 + v (Var 2),
    /// x0 ~ N(0, 1) → E[x0 | z] = z/4, Var = 3/4.
    @Test func rtsMatchesClosedForm() {
        let n = Eskf.n
        let run = FusionEngine.Run()
        let I = Matrix.identity(n)
        let z = 2.0
        // Knoten 0: nach „Update“, P = 1
        run.nodeT = [0, 1]
        run.nodePm = [I, I.scaled(2)]
        // Zustand 0: P⁻1 = 2, R = 2 → K = 0,5, P⁺1 = 1, Korrektur d1 = 0,5 z (übrige Zustände beliebig)
        run.nodePp = [I, I]
        var pp1 = I.scaled(2.0 / 3.0)
        pp1[0, 0] = 1
        run.nodePp[1] = pp1
        run.nodePhi = [I, I]
        var d1 = [Double](repeating: 0, count: n)
        d1[0] = 0.5 * z
        run.nodeD = [[Double](repeating: 0, count: n), d1]
        run.dense = [(0, .zero, .zero, SO3.identity, 0, .zero)]
        let s = FusionEngine.smooth(run, tuning: .standard)
        #expect(abs(s[0].east - z / 4) < 1e-12)
        #expect(abs(s[0].sigmaEast - (0.75).squareRoot()) < 1e-12)
    }

    @Test func staticDetectionAndReposition() async throws {
        let demo = try await Self.loadDemo()
        let input = try #require(demo.input())
        let mask = FusionEngine.staticMask(input.imu, tuning: .standard)
        // 0–20 s Stand (Eingabe beginnt bei 0 s der Demo), Fahrt danach
        let standing = input.imu.indices.filter { input.imu[$0].t > 2 && input.imu[$0].t < 18 }
        let riding = input.imu.indices.filter { input.imu[$0].t > 40 && input.imu[$0].t < 60 }
        #expect(Double(standing.count { mask[$0] }) / Double(standing.count) > 0.9)
        #expect(riding.count { mask[$0] } == 0)
        #expect(FusionEngine.repositionTimes(input, tuning: .standard).isEmpty)
        // Umstecken: ab 100 s liegt das iPhone um 90° gekippt
        var turned = input
        let tilt = SO3.quaternion(SO3.exp(SIMD3(.pi / 2, 0, 0)))
        for i in turned.imu.indices where turned.imu[i].t > 100 { turned.imu[i].q = turned.imu[i].q * tilt }
        let splits = FusionEngine.repositionTimes(turned, tuning: .standard)
        #expect(splits.count == 1)
        #expect(abs((splits.first ?? 0) - 100) < 2)
    }

    // MARK: Speicher und Export

    @Test func codecRoundTripAndExport() async throws {
        let demo = try await Self.loadDemo()
        let input = try #require(demo.input())
        let run = try #require(FusionEngine.fuse(input))
        let data = FusedRunCodec.encode(run)
        #expect(data.count < 100 + run.samples.count * FusedRunCodec.bytesPerSample + 2000)
        let back = try #require(FusedRunCodec.decode(data))
        #expect(back.samples.count == run.samples.count)
        #expect(back.quality == run.quality)
        #expect(back.frame == run.frame)
        for (a, b) in zip(run.samples, back.samples).prefix(500) {
            #expect(abs(a.east - b.east) < 1e-2 && abs(a.t - b.t) < 1e-3)
        }
        let csv = String(decoding: FusedRunCSVExporter().export(run, name: "Test"), as: UTF8.self)
        #expect(csv.split(separator: "\n").count == run.samples.count + 1)
        #expect(csv.hasPrefix("t,time,E,N,U,lat,lon"))
        let gpx = String(decoding: FusedRunGPXExporter().export(run, name: "A & B"), as: UTF8.self)
        #expect(gpx.components(separatedBy: "<trkpt").count - 1 == run.samples.count)
        #expect(gpx.contains("A &amp; B"))
    }

    @MainActor @Test func repositoryStoresFusedRunAndBackupKeepsIt() async throws {
        let demo = try await Self.loadDemo()
        let input = try #require(demo.input())
        let run = try #require(FusionEngine.fuse(input))
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let day = try repo.startDay(at: demo.start)
        day.isActive = false
        let segment = Segment(kind: .run, start: demo.start + 23, end: demo.start + 149, startIndex: 0, endIndex: 1)
        try repo.store(fused: run.trimmed(from: segment.start, to: segment.end), from: segment.start, to: segment.end, in: day)
        #expect(repo.fusedRun(for: segment, in: day) != nil)
        #expect(repo.hasFusedRun(start: segment.start, end: segment.end, in: day))
        // ein zweites Mal ersetzt das erste
        try repo.store(fused: run, from: segment.start, to: segment.end, in: day)
        #expect(day.fusedRuns.count == 1)
        // andere Abfahrt: keine Bahn
        let other = Segment(kind: .run, start: demo.start + 500, end: demo.start + 600, startIndex: 0, endIndex: 1)
        #expect(repo.fusedRun(for: other, in: day) == nil)

        let backup = BackupService(repository: repo)
        let data = try backup.exportData(appVersion: "test")
        let repo2 = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        #expect(try BackupService(repository: repo2).importData(data) == 1)
        let day2 = try #require(try repo2.day(id: day.id))
        #expect(repo2.fusedRun(for: segment, in: day2)?.samples.count == run.samples.count)
    }

    /// Ende zu Ende: Fusion aus Rohdaten im Speicher (wie nach einer Abfahrt), auf die Abfahrt gekürzt.
    @Test func serviceComputesFromMemorySource() async throws {
        let demo = try await Self.loadDemo()
        let start = demo.start + 23, end = demo.start + 149
        let results = FusionService.fuse(runs: [(start, end)],
                                         source: .memory(locations: demo.locations, altitudes: demo.altitudes,
                                                         batches: demo.batches, imuFiles: []),
                                         tuning: .standard)
        let run = try #require(results.first?.2)
        #expect(run.date(of: run.samples.first!) >= start.addingTimeInterval(-0.1))
        #expect(run.date(of: run.samples.last!) <= end.addingTimeInterval(0.1))
    }
}
