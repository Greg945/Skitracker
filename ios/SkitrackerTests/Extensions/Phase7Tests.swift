import Foundation
import Testing
@testable import Skitracker

/// Wartezeiten, Technik, Sturz-Hinweis, Wetter (Phase 7).
@MainActor
struct Phase7Tests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 790_000_000)
    private var vienna: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return c
    }

    // MARK: Wartezeiten

    private func seg(_ kind: SegmentKind, _ from: TimeInterval, _ to: TimeInterval, lift: String? = nil) -> Segment {
        var s = Segment(kind: kind, start: t0 + from, end: t0 + to, startIndex: 0, endIndex: 0)
        if let lift { s.matches = [ElementMatch(key: lift, elementID: lift, startIndex: 0, endIndex: 0, distance: 1000)] }
        return s
    }

    @Test func waitTimesPerLiftAndHour() {
        let a = [seg(.queue, 0, 300), seg(.lift, 300, 900, lift: "lift:A1"), seg(.run, 900, 1500),
                 seg(.lift, 1500, 2000, lift: "lift:A1"), seg(.run, 2000, 2400),
                 seg(.queue, 2400, 2460), seg(.lift, 2460, 2900, lift: "lift:B2")]
        let w = WaitTimes(days: [.init(id: UUID(), date: t0, segments: a, maxAltitude: nil)], calendar: vienna)
        #expect(w.liftRides == 3)
        #expect(w.total == 360)
        let a1 = try! #require(w.stats(for: "lift:A1"))
        #expect(a1.count == 2)
        #expect(a1.average == 150)
        #expect(a1.longest == 300)
        #expect(w.lifts.first?.key == "lift:A1")
        #expect(w.stats(for: "lift:B2")?.median == 60)
        #expect(!w.byHour.isEmpty)
    }

    @Test func waitTimesFromReplayDays() async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var engine = TrackingEngine()
        for e in log.entries { _ = engine.process(e.event) }
        let points = engine.drainPoints()
        let resort = try ResortLoader().load("ischgl")
        let segments = DayAnalyzer(resortFor: { _ in resort }).analyze(points).segments
        for run in DaySummary(segments: segments).runs {
            let t = TurnAnalysis.analyze(points[run.startIndex...run.endIndex])
            print("Abfahrt", Int(run.distance), "m:", t.map { "\($0.turns) Schwünge, \($0.style.title)" } ?? "-")
        }
        let w = WaitTimes(days: [.init(id: UUID(), date: points[0].timestamp, segments: segments, maxAltitude: nil)])
        #expect(w.liftRides == DaySummary(segments: segments).lifts.count)
        #expect(!w.lifts.isEmpty)
    }

    // MARK: Technik

    /// Schlangenlinie entlang der Falllinie: Halbwelle = ein Schwung.
    private func slalom(turnLength: Double, amplitude: Double, length: Double, noise: Double = 0) -> [TrackPoint] {
        let proj = LocalProjection(origin: GeoPoint(latitude: 46.97, longitude: 10.29))
        var rng = SystemRandomNumberGenerator()
        return stride(from: 0.0, through: length, by: 5).enumerated().map { i, s in
            let east = amplitude * sin(.pi * s / turnLength) + (noise > 0 ? Double.random(in: -noise...noise, using: &rng) : 0)
            return TrackPoint(timestamp: t0 + Double(i), coordinate: proj.unproject(east: east, north: -s),
                              altitude: 2500 - s * 0.3, speed: 10, horizontalAccuracy: 5)
        }
    }

    @Test func countsTurnsOfASlalom() throws {
        let pts = slalom(turnLength: 20, amplitude: 5, length: 600)
        let a = try #require(TurnAnalysis.analyze(pts[...]))
        #expect(abs(a.turns - 30) <= 3, "\(a.turns) Schwünge")
        #expect(abs((a.averageTurnLength ?? 0) - 20) < 3)
        #expect((a.rhythm ?? 0) > 80)
        #expect(a.style == .mediumTurns)
    }

    @Test func longCarvingTurns() throws {
        let a = try #require(TurnAnalysis.analyze(slalom(turnLength: 45, amplitude: 10, length: 900)[...]))
        #expect(abs(a.turns - 20) <= 3, "\(a.turns) Schwünge")
        #expect(a.style == .longTurns)
    }

    @Test func straightLineHasNoTurns() throws {
        let a = try #require(TurnAnalysis.analyze(slalom(turnLength: 20, amplitude: 0, length: 500, noise: 1)[...]))
        #expect(a.turns <= 2)
        #expect(a.style == .straight)
    }

    @Test func tooShortRunIsSkipped() {
        #expect(TurnAnalysis.analyze(slalom(turnLength: 20, amplitude: 5, length: 80)[...]) == nil)
    }

    // MARK: Sturz

    private func reading(_ t: TimeInterval, speed: Double, at p: GeoPoint) -> LocationReading {
        LocationReading(timestamp: t0 + t, coordinate: p, altitude: 2000, horizontalAccuracy: 5, speed: speed)
    }

    private let slope = GeoPoint(latitude: 46.96, longitude: 10.30)

    private func run(_ readings: [LocationReading], detector: FallDetector = FallDetector()) -> [FallDetector.Alert] {
        var d = detector
        return readings.compactMap { d.process($0) }
    }

    @Test func abruptStopThenLyingStillAlerts() {
        var r = (0..<10).map { reading(Double($0), speed: 14, at: slope) }
        r.append(reading(10, speed: 6, at: slope))
        r += (11..<80).map { reading(Double($0), speed: 0.2, at: slope) }
        let alerts = run(r)
        #expect(alerts.count == 1)
        #expect(alerts.first?.speedBefore == 14)
    }

    /// Wer auf dem iPhone liegt, schirmt das GPS ab: grobe Orte oder gar keine mehr.
    @Test func alertsWithPoorOrLostGPSAfterTheFall() {
        func fall() -> FallDetector {
            var d = FallDetector()
            for s in 0..<10 { _ = d.process(reading(Double(s), speed: 14, at: slope)) }
            _ = d.process(reading(10, speed: 0.2, at: slope))
            return d
        }
        func height(_ t: Double, _ h: Double) -> AltitudeReading {
            AltitudeReading(timestamp: Date(timeIntervalSince1970: t), relativeAltitude: h, pressure: nil)
        }
        var coarse = fall(), lost = fall(), riding = fall()
        var coarseAlerts = 0, lostAlerts = 0, ridingAlerts = 0
        for s in 11..<80 {
            var r = reading(Double(s), speed: 1.5, at: GeoMath.destination(from: slope, bearing: Double(s * 50), distance: 30))
            r.horizontalAccuracy = 45
            if coarse.process(r) != nil { coarseAlerts += 1 }
            if lost.process(height(Double(s), 0)) != nil { lostAlerts += 1 }
            if riding.process(height(Double(s), s < 25 ? 0 : Double(25 - s) * 3)) != nil { ridingAlerts += 1 }
        }
        #expect(coarseAlerts == 1)
        #expect(lostAlerts == 1)
        #expect(ridingAlerts == 0)   // im Funkloch weitergefahren
    }

    @Test func stopAndSkiOnDoesNotAlert() {
        var r = (0..<10).map { reading(Double($0), speed: 14, at: slope) }
        r += (10..<30).map { reading(Double($0), speed: 0.3, at: slope) }
        let away = GeoPoint(latitude: 46.9595, longitude: 10.30)
        r += (30..<90).map { reading(Double($0), speed: 6, at: away) }
        #expect(run(r).isEmpty)
    }

    /// Wer nach dem Hinweis weiterfährt, nimmt ihn damit zurück; Zittern am Ort, Gehen und ein Ausreißer nicht.
    @Test func ridingOnWithdrawsTheAlert() throws {
        var d = FallDetector()
        let alert = FallDetector.Alert(time: Date(timeIntervalSince1970: 0), coordinate: slope, speedBefore: 14)
        let away = GeoPoint(latitude: slope.latitude + 0.002, longitude: slope.longitude)   // gut 200 m
        func recovers(_ r: [LocationReading]) -> Bool { r.contains { d.hasRecovered(from: alert, $0) } }
        #expect(!recovers((0..<60).map { reading(Double($0), speed: 6, at: slope) }))
        #expect(!recovers((60..<120).map { reading(Double($0), speed: 1.5, at: away) }))
        #expect(!recovers([reading(120, speed: 9, at: away), reading(121, speed: 0.5, at: away), reading(127, speed: 9, at: away)]))
        #expect(recovers((130..<140).map { reading(Double($0), speed: 8, at: away) }))
    }

    @Test func slowStopDoesNotAlert() {
        var r = (0..<10).map { reading(Double($0), speed: 6, at: slope) }
        r += (10..<90).map { reading(Double($0), speed: 0, at: slope) }
        #expect(run(r).isEmpty)
    }

    @Test func noAlertAtLiftBase() {
        var r = (0..<10).map { reading(Double($0), speed: 14, at: slope) }
        r += (10..<90).map { reading(Double($0), speed: 0, at: slope) }
        #expect(run(r, detector: FallDetector(liftBases: [GeoPoint(latitude: 46.9603, longitude: 10.3001)])).isEmpty)
    }

    @Test(arguments: PowerPolicyTests.replays)
    func replaysRaiseNoFalseAlarms(file: String) async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var d = FallDetector(resort: try ResortLoader().load("ischgl"))
        var alerts = 0
        for e in log.entries {
            if case .location(let r) = e.event, d.process(r) != nil { alerts += 1 }
            if case .altitude(let r) = e.event, d.process(r) != nil { alerts += 1 }
        }
        #expect(alerts == 0)
    }

    // MARK: Wetter

    @Test func parsesOpenMeteoSample() throws {
        let w = try OpenMeteo.parse(Data(WeatherSample.json.utf8))
        #expect(w.valley.elevation < w.summit.elevation)
        #expect(w.summit.days.count == 3)
        #expect(w.summit.days[1].snowfall > 10)
        #expect(WeatherCode.hint(w.summit.days[1]) != nil || w.summit.days[1].maxGusts >= 70)
        #expect(WeatherCode.title(w.summit.current.code) == "Schneefall")
    }

    @Test func weatherPointsFromIschgl() throws {
        let p = try #require(WeatherPoints(resort: try ResortLoader().load("ischgl")))
        #expect(p.valleyElevation < 1500)
        #expect(p.summitElevation > 2700)
        let url = OpenMeteo.url(for: p).absoluteString
        #expect(url.contains("elevation="))
        #expect(url.contains("forecast_days=3"))
    }

    @Test func oldAutomationSettingsKeepValues() throws {
        let old = Data(#"{"autoStart":true,"startMode":"automatic","autoStop":true}"#.utf8)
        let s = try JSONDecoder().decode(AutomationSettings.self, from: old)
        #expect(s.autoStart && s.autoStop && s.fallHint)
        #expect(s.startMode == .automatic)
    }
}
