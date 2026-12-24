import Foundation
import Testing
@testable import Skitracker

/// Neue Sensoren für bessere Genauigkeit (8.12.2026): absolute Höhe, Bewegungssensoren,
/// Rohdaten-Aufzeichnung und das Sensor-Labor.
struct SensorAccuracyTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let p = GeoPoint(latitude: 46.97, longitude: 10.29)

    private func baro(_ s: TimeInterval, _ rel: Double) -> SensorEvent {
        .altitude(AltitudeReading(timestamp: t0 + s, relativeAltitude: rel, pressure: 80))
    }

    private func absolute(_ s: TimeInterval, _ alt: Double, accuracy: Double = 6) -> SensorEvent {
        .absoluteAltitude(AbsoluteAltitudeReading(timestamp: t0 + s, altitude: alt, accuracy: accuracy, precision: 0.5))
    }

    private func gps(_ s: TimeInterval, alt: Double, vAcc: Double = 8) -> SensorEvent {
        .location(LocationReading(timestamp: t0 + s, coordinate: p, altitude: alt, horizontalAccuracy: 5,
                                  verticalAccuracy: vAcc, speed: 0, speedAccuracy: 0.5))
    }

    // MARK: Höhe

    /// Apples absolute Höhe beruht auf demselben Barometer und springt beim Neukalibrieren: Sie ist nur
    /// Startwert, solange kein GPS da ist (KORREKTUR2 1).
    @Test func absoluteAltitudeIsOnlyAStartValueWithoutGPS() {
        var engine = TrackingEngine()
        engine.process(baro(0, 0))
        engine.process(absolute(0.5, 1820))
        #expect(abs((engine.metrics.currentAltitude ?? 0) - 1820) < 0.01)
        engine.process(baro(1, 3))
        #expect(abs((engine.metrics.currentAltitude ?? 0) - 1823) < 0.01)
        // Mit GPS zählt die absolute Höhe nicht mehr; der Versatz kommt aus dem Median der ersten Fixes.
        for s in 2...12 { engine.process(gps(Double(s), alt: 1850 + (s.isMultiple(of: 2) ? 2 : -2), vAcc: 5)) }
        engine.process(absolute(12.5, 1700))
        engine.process(baro(13, 3))
        #expect(abs((engine.metrics.currentAltitude ?? 0) - 1850) < 2.5)
    }

    @Test func singleGPSFixDoesNotSetTheOffset() {
        var engine = TrackingEngine()
        engine.process(baro(0, 0))
        engine.process(gps(0.2, alt: 1880, vAcc: 5))   // ein Ausreißer zu Beginn
        for s in 1...10 { engine.process(gps(Double(s), alt: 1850, vAcc: 5)) }
        engine.process(baro(11, 0))
        #expect(abs((engine.metrics.currentAltitude ?? 0) - 1850) < 0.5)
    }

    @Test func inaccurateAbsoluteAltitudeIsIgnored() {
        var engine = TrackingEngine()
        engine.process(baro(0, 0))
        engine.process(absolute(0.5, 1700, accuracy: 80))
        engine.process(gps(0.6, alt: 1850, vAcc: 5))
        engine.process(baro(0.7, 0))
        #expect(abs((engine.metrics.currentAltitude ?? 0) - 1850) < 0.01)
    }

    @Test func barometerOffsetSlowlyFollowsGPS() {
        var engine = TrackingEngine()
        engine.process(baro(0, 0))
        for s in 1...10 { engine.process(gps(Double(s), alt: 2000, vAcc: 5)) }
        // Barometer driftet 10 m nach oben (Wetter), GPS bleibt (τ ≈ 5 min).
        for s in 11...1200 {
            engine.process(baro(Double(s), Double(s - 10) / 119))
            engine.process(gps(Double(s) + 0.5, alt: 2000, vAcc: 5))
        }
        let alt = engine.metrics.currentAltitude ?? 0
        #expect(alt < 2004, "Drift wird nachgezogen, ist \(alt)")
        #expect(engine.metrics.ascent <= 10.5, "Drift zählt höchstens so viel, wie das Barometer steigt")
    }

    @Test func absoluteAltitudeWithoutBarometerIsUsedDirectly() {
        var engine = TrackingEngine()
        engine.process(absolute(0, 1500))
        #expect(engine.metrics.currentAltitude == 1500)
    }

    @Test func oldEngineStateWithoutNewFieldsStillDecodes() throws {
        var engine = TrackingEngine()
        engine.process(baro(0, 0))
        engine.process(gps(1, alt: 1500))
        engine.process(baro(1.5, 0))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(engine)) as! [String: Any]
        var tuning = json["tuning"] as! [String: Any]
        for key in ["maxAbsoluteAltitudeAccuracy", "absoluteAltitudeCorrectionGain", "absoluteAltitudeHold",
                    "maxLocationAgeAtStart"] { tuning.removeValue(forKey: key) }
        json["tuning"] = tuning
        let decoded = try JSONDecoder().decode(TrackingEngine.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.tuning == .standard)
        #expect(decoded.metrics.currentAltitude == 1500)
    }

    // MARK: Bewegungs-Coprozessor

    @Test func activityStartDateDoesNotMoveTheDayStart() {
        var engine = TrackingEngine()
        let old = t0 - 3 * 3600
        engine.process(.activity(ActivityReading(timestamp: t0, kind: .stationary, confidence: .high, since: old)))
        engine.process(gps(1, alt: 1500))
        #expect(engine.metrics.startDate == t0)
        var snap = SensorSnapshot()
        snap.record(.activity(ActivityReading(timestamp: t0, kind: .stationary, confidence: .high, since: old)))
        #expect(snap.activitySince == old)
        #expect(snap.firstEvent == t0)
    }

    // MARK: Sturz mit Bewegungssensoren

    private func fallRun(impact: Double?) -> Int {
        var d = FallDetector()
        var alerts = 0
        func loc(_ s: Double, _ v: Double) -> LocationReading {
            LocationReading(timestamp: t0 + s, coordinate: p, altitude: 2000, horizontalAccuracy: 5, speed: v)
        }
        for s in 0..<80 {
            if let impact {
                d.noteMotion(MotionReading(timestamp: t0 + Double(s), peakAcceleration: s == 10 ? impact : 0.2,
                                           vibration: 0.1, rotation: 0.3, sampleCount: 25))
            }
            let v: Double = s < 10 ? 14 : s == 10 ? 6 : 0.2
            if d.process(loc(Double(s), v)) != nil { alerts += 1 }
        }
        return alerts
    }

    @Test func fallNeedsImpactWhenMotionSensorsRun() {
        #expect(fallRun(impact: nil) == 1, "ohne Bewegungssensoren wie bisher")
        #expect(fallRun(impact: 3.2) == 1, "mit Stoß")
        #expect(fallRun(impact: 0.6) == 0, "weiches Abschwingen ist kein Sturz")
    }

    /// Im Liegen springen einzelne GPS-Werte; wer wirklich weiterfährt, bewegt sich mehrmals hintereinander.
    @Test func fallSurvivesSingleGPSGlitches() {
        func alerts(moving: Set<Int>) -> Int {
            var d = FallDetector()
            return (0..<80).count { s in
                let v: Double = s < 10 ? 14 : s == 10 ? 6 : moving.contains(s) ? 3 : 0.2
                return d.process(LocationReading(timestamp: t0 + Double(s), coordinate: p, altitude: 2000, horizontalAccuracy: 5, speed: v)) != nil
            }
        }
        #expect(alerts(moving: [20, 31, 32, 44]) == 1)
        #expect(alerts(moving: [25, 26, 27]) == 0)
    }

    // MARK: Rohdaten

    @Test func replayEncoderRoundTripsAllEventKinds() throws {
        let enc = ReplayEncoder(startDate: t0)
        let events: [SensorEvent] = [
            .location(LocationReading(timestamp: t0 + 1, coordinate: GeoPoint(latitude: 46.9712345, longitude: 10.2912345),
                                      altitude: 2010.5, horizontalAccuracy: 4.5, verticalAccuracy: 3,
                                      speed: 12.345, speedAccuracy: 0.4, course: 181.5, courseAccuracy: 9)),
            baro(1.5, -2.125),
            absolute(2, 2008.25),
            .activity(ActivityReading(timestamp: t0 + 3, kind: .automotive, confidence: .medium, since: t0 - 20)),
            .motion(MotionReading(timestamp: t0 + 4, peakAcceleration: 1.234, vibration: 0.321, rotation: 0.5, sampleCount: 25)),
        ]
        let text = ([enc.headerLine(name: "Test", source: "unit")] + events.map(enc.line(for:))).joined(separator: "\n")
        let log = try ReplayParser.parse(Data(text.utf8))
        #expect(log.entries.count == events.count)
        for (entry, original) in zip(log.entries, events) {
            #expect(abs(entry.event.timestamp.timeIntervalSince(original.timestamp)) < 0.001)
            switch (entry.event, original) {
            case (.location(let a), .location(let b)):
                #expect(abs(a.coordinate.latitude - b.coordinate.latitude) < 1e-6)
                #expect(a.speed == b.speed && a.courseAccuracy == 9 && a.verticalAccuracy == 3)
            case (.altitude(let a), .altitude(let b)):
                #expect(a.relativeAltitude == b.relativeAltitude)
            case (.absoluteAltitude(let a), .absoluteAltitude(let b)):
                #expect(a == b)
            case (.activity(let a), .activity(let b)):
                #expect(a == b)
            case (.motion(let a), .motion(let b)):
                #expect(a == b)
            default:
                Issue.record("Art passt nicht: \(entry.event)")
            }
        }
    }

    @Test @MainActor func rawRecorderWritesReadableReplay() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "raw-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let recorder = try RawSensorRecorder(directory: dir, startDate: t0)
        for s in 0..<500 { recorder.record(baro(Double(s), Double(s) * 0.1)) }
        recorder.record(gps(500, alt: 1500))
        recorder.close()
        let log = try ReplayParser.parse(Data(contentsOf: recorder.url))
        #expect(log.entries.count == 501)
        #expect(log.header.startDate == t0)
        #expect(recorder.url.pathExtension == "skireplay")
        #expect(ReplayCatalog(documentsDirectory: dir).items().contains { $0.url.lastPathComponent == recorder.url.lastPathComponent })
    }

    // MARK: Sensor-Labor

    @Test func seriesStatsAndWindow() {
        var s = SensorSeries(channelCount: 2)
        for i in 0..<1000 { s.append(time: Double(i) / 100, values: [Double(i), i == 500 ? .nan : 1]) }
        #expect(s.count == 1000)
        #expect(s.stats[0].min == 0 && s.stats[0].max == 999)
        #expect(s.stats[1].count == 999, "nan zählt nicht")
        #expect(abs((s.rate ?? 0) - 100) < 0.5)
        let w = s.window(channel: 0, seconds: 2, maxPoints: 1000)
        #expect((200...201).contains(w.count))
        #expect(abs((w.first?.t ?? 0) - 8) <= 0.011)
    }

    @Test func windowDecimationKeepsSpikes() {
        var s = SensorSeries(channelCount: 1)
        for i in 0..<10_000 { s.append(time: Double(i) / 100, values: [i == 4_321 ? 50 : 0]) }
        let w = s.window(channel: 0, seconds: 100, maxPoints: 200)
        #expect(w.count <= 200)
        #expect(w.contains { $0.v == 50 }, "Stoß muss sichtbar bleiben")
    }

    @Test func seriesDropsOldestHalfAtCapacity() {
        var s = SensorSeries(channelCount: 1, capacity: 100)
        for i in 0..<101 { s.append(time: Double(i), values: [Double(i)]) }
        #expect(s.count == 51)
        #expect(s.dropped == 50)
        #expect(s.times.first == 50)
    }

    @Test func csvHasHeaderAndRows() {
        var s = SensorSeries(channelCount: 2)
        s.append(time: 0, values: [1.5, .nan])
        s.append(time: 0.01, values: [2, 3])
        let csv = s.csv(channels: LabSensor.pressure.channels, startDate: t0)
        let lines = csv.split(separator: "\n")
        #expect(lines.count == 4)
        #expect(lines[1] == "Zeit (s);Luftdruck (hPa);Höhe relativ (m)")
        #expect(lines[2] == "0.0000;1.500;")
    }

    @Test func everyLabSensorHasChannels() {
        for sensor in LabSensor.allCases {
            #expect(!sensor.channels.isEmpty)
            #expect(sensor.channels.contains { $0.charted })
        }
    }

    @Test func inclinometer() throws {
        let flat = try #require(Inclinometer.slopeDegrees(gravityX: 0, y: 0, z: -9.81))
        #expect(flat < 0.01)
        let d45 = try #require(Inclinometer.slopeDegrees(gravityX: 0, y: -6.937, z: -6.937))
        #expect(abs(d45 - 45) < 0.01)
        #expect(abs(Inclinometer.percent(degrees: 45) - 100) < 0.01)
        // Drehung des iPhones auf dem Hang ändert den Winkel nicht.
        let rotated = try #require(Inclinometer.slopeDegrees(gravityX: -4.905, y: -4.905, z: -6.937))
        #expect(abs(rotated - 45) < 0.01)
        #expect(Inclinometer.rating(percent: 20) == .blue)
        #expect(Inclinometer.rating(percent: 35) == .red)
        #expect(Inclinometer.rating(percent: 60) == .black)
        #expect(Inclinometer.slopeDegrees(gravityX: 0, y: 0, z: 0) == nil)
    }
}
