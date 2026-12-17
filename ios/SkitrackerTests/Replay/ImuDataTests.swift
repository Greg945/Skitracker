import Foundation
import Testing
@testable import Skitracker

/// IMU-Rohdaten: Bündeln, `.skimotion`-Format, Replay mit Begleitdatei (FUSION_PLAN 4, Phase 1).
struct ImuDataTests {
    private func sample(_ t: Double, _ k: Double = 0) -> ImuSample {
        ImuSample(uptime: t, f: Vector3(x: k, y: -1, z: 0.5), w: Vector3(x: 0.1, y: k, z: -0.2),
                  q: Quaternion(x: 0.1, y: 0.2, z: 0.3, w: (1 - 0.14).squareRoot()))
    }

    @Test(arguments: [25.0, 50.0, 100.0])
    func batcherDeliversOnePacketPerSecond(rate: Double) {
        var batcher = ImuBatcher()
        var batches: [ImuBatch] = []
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for i in 0..<Int(rate * 10) {
            let t = 100 + Double(i) / rate
            if let b = batcher.add(sample(t), now: start.addingTimeInterval(t - 100), uptime: t) { batches.append(b) }
        }
        #expect(batches.count >= 9 && batches.count <= 10)
        for b in batches {
            #expect(abs(Double(b.samples.count) - rate) <= 1)
            // Anker: Datum und Laufzeit gehören zusammen
            #expect(abs(b.date(of: b.samples.last!).timeIntervalSince(b.timestamp)) < 1e-9)
        }
    }

    @Test func codecRoundTripKeepsAnchorsAndValues() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let header = ImuFileCodec.Header(sampleRate: 50, startDate: start)
        var data = ImuFileCodec.encodeHeader(header)
        var batches: [ImuBatch] = []
        for k in 0..<3 {
            let samples = (0..<50).map { sample(5000 + Double(k) + Double($0) / 50, Double($0)) }
            let b = ImuBatch(timestamp: start.addingTimeInterval(Double(k) + 0.987654),
                             anchorUptime: 5000 + Double(k) + 0.99, samples: samples)
            batches.append(b)
            data.append(ImuFileCodec.encodeBlock(b, compress: k == 1))
        }
        let decoded = try ImuFileCodec.decode(data)
        #expect(decoded.header.sampleRate == 50)
        #expect(decoded.header.startDate == start)
        #expect(decoded.batches.count == 3)
        for (a, b) in zip(batches, decoded.batches) {
            #expect(a.timestamp == b.timestamp)
            #expect(a.anchorUptime == b.anchorUptime)
            #expect(a.samples.count == b.samples.count)
            for (x, y) in zip(a.samples, b.samples) {
                #expect(abs(x.uptime - y.uptime) < 1e-4)
                #expect(abs(x.f.x - y.f.x) < 1e-5 && abs(x.w.y - y.w.y) < 1e-5 && abs(x.q.w - y.q.w) < 1e-6)
                #expect(abs(a.date(of: x).timeIntervalSince(b.date(of: y))) < 1e-4)
            }
        }
        // Zeitfenster: nur der mittlere Block (± Rand)
        let mid = ImuFileCodec.batches(in: data, from: start.addingTimeInterval(1.5), to: start.addingTimeInterval(1.6))
        #expect(!mid.isEmpty)
        // abgeschnittene Datei: letzter Block fehlt, Rest lesbar
        let cut = try ImuFileCodec.decode(data.prefix(data.count - 30))
        #expect(cut.batches.count == 2)
        #expect(ImuFileCodec.bytesPerSample == 44)
    }

    @Test func notAnImuFileIsRejected() {
        #expect(throws: ImuFileCodec.DecodeError.notAnImuFile) { try ImuFileCodec.decode(Data("hello world, nothing".utf8)) }
    }

    /// Recorder schreibt IMU in die Begleitdatei, das Replay liest beides wieder.
    @Test @MainActor func recorderWritesCompanionFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "imu-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let recorder = try RawSensorRecorder(directory: dir, startDate: start)
        recorder.record(.location(LocationReading(timestamp: start.addingTimeInterval(1), coordinate: GeoPoint(latitude: 47, longitude: 10.3),
                                                  altitude: 2000, horizontalAccuracy: 4, verticalAccuracy: 3,
                                                  speed: 5, speedAccuracy: 0.3, course: 90, courseAccuracy: 2)))
        for k in 0..<3 {
            let samples = (0..<100).map { sample(1000 + Double(k) + Double($0) / 100) }
            recorder.record(.imu(ImuBatch(timestamp: start.addingTimeInterval(Double(k) + 1), anchorUptime: 1001 + Double(k), samples: samples)))
        }
        recorder.close()
        #expect(recorder.imuSampleCount == 300)
        let log = try await ReplayParser.load(contentsOf: recorder.url)
        #expect(log.header.imuFile == recorder.imuURL.lastPathComponent)
        let imu = log.entries.compactMap { if case .imu(let b) = $0.event { b } else { nil } }
        #expect(imu.count == 3)
        #expect(imu.flatMap(\.samples).count == 300)
        // Store zählt und löscht nur die IMU-Datei
        let store = RawDataStore(directory: dir)
        #expect(store.usage().imuFiles == 1)
        #expect(store.removeAllIMU() == 1)
        #expect(FileManager.default.fileExists(atPath: recorder.url.path))
    }

    /// Mitgelieferte Fusion-Demo: 100 Hz, Pakete pro Sekunde, Sekunden-Werte aus den Rohdaten.
    @Test func fusionDemoReplayHasImuAndMotion() async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_fusion_demo.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let batches = log.entries.compactMap { if case .imu(let b) = $0.event { b } else { nil } }
        #expect(batches.count >= 145 && batches.count <= 151)
        let samples = batches.flatMap(\.samples)
        #expect(samples.count > 14_000)
        let span = samples.last!.uptime - samples.first!.uptime
        #expect(abs(Double(samples.count - 1) / span - 100) < 1)
        let motion = log.entries.compactMap { if case .motion(let m) = $0.event { m } else { nil } }
        #expect(motion.count >= 140)
        #expect(motion.contains { abs($0.yawRate ?? 0) > 0.2 })     // Schwünge sichtbar (Oberkörper dreht nur teilweise mit)
        // Konvention der Demo: Gerät → Referenz; Schwerkraft zeigt im Stand fast genau nach −y (aufrecht)
        #expect(QuaternionConvention.detect(Array(samples.prefix(6000))) == .deviceToReference)
        let g = QuaternionConvention.deviceToReference.gravity(samples[100].q)
        #expect(g.y < -0.9)
        #expect((samples[100].f - g).length < 0.05)                  // im Stand: gemessen ≈ Schwerkraft
    }
}
