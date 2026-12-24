import Foundation
import Testing
@testable import Skitracker

/// Akku-Steuerung und Automatik (Phase 5). Der Verbrauch selbst ist nur am iPhone messbar; hier wird
/// geprüft, dass die Policy in jedem Abschnitt die richtigen GPS-Raten wählt.
@MainActor
struct PowerPolicyTests {
    static let replays = ["ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay", "ischgl_real_day.skireplay"]

    private func load(_ file: String) async throws -> ReplayLog {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        return try await ReplayParser.load(contentsOf: item.url)
    }

    /// Zeitanteile der Zustände je Soll-Abschnitt.
    private func timeline(_ log: ReplayLog, settings: PowerSettings = .standard) -> [(offset: TimeInterval, state: PowerPolicy.State)] {
        var policy = PowerPolicy(settings: settings)
        var out: [(TimeInterval, PowerPolicy.State)] = []
        for e in log.entries {
            _ = policy.process(e.event)
            if out.last?.1 != policy.state { out.append((e.offset, policy.state)) }
        }
        return out
    }

    private func share(_ tl: [(offset: TimeInterval, state: PowerPolicy.State)], _ state: PowerPolicy.State,
                       in range: ClosedRange<TimeInterval>) -> Double {
        guard range.upperBound > range.lowerBound else { return 0 }
        var t = 0.0
        for (i, s) in tl.enumerated() where s.state == state {
            let end = i + 1 < tl.count ? tl[i + 1].offset : .infinity
            let lo = max(s.offset, range.lowerBound), hi = min(end, range.upperBound)
            if hi > lo { t += hi - lo }
        }
        return t / (range.upperBound - range.lowerBound)
    }

    private func intervals(_ log: ReplayLog) -> [(kind: SegmentKind, range: ClosedRange<TimeInterval>)] {
        log.truth.indices.map { i in
            let end = i + 1 < log.truth.count ? log.truth[i + 1].offset : log.duration
            return (log.truth[i].kind, log.truth[i].offset...max(end, log.truth[i].offset))
        }
    }

    @Test(arguments: replays)
    func statesFollowTheDay(file: String) async throws {
        let log = try await load(file)
        let tl = timeline(log)
        for (kind, range) in intervals(log) {
            let duration = range.upperBound - range.lowerBound
            switch kind {
            case .lift where duration > 120:
                // Nach kurzer Anlaufzeit (Steigrate über 30 s) ist GPS im Lift gedrosselt.
                let inner = (range.lowerBound + 45)...range.upperBound
                #expect(share(tl, .lift, in: inner) > 0.8, "\(file) Lift bei \(Int(range.lowerBound)) s")
            case .run:
                // Während der Abfahrt nie gedrosselt.
                #expect(share(tl, .moving, in: range) > 0.95, "\(file) Abfahrt bei \(Int(range.lowerBound)) s")
            case .pause where duration > 600:
                #expect(share(tl, .stationary, in: range) > 0.6, "\(file) Pause bei \(Int(range.lowerBound)) s")
            default: break
            }
        }
    }

    /// Nach einer Pause wacht GPS schnell auf: spätestens 20 s nach Beginn der Abfahrt oder Liftfahrt.
    @Test(arguments: replays)
    func wakesQuicklyAfterAPause(file: String) async throws {
        let log = try await load(file)
        let tl = timeline(log)
        for (kind, range) in intervals(log) where kind == .run || kind == .lift {
            let start = range.lowerBound + 20
            let state = tl.last { $0.offset <= start }?.state
            #expect(state != .stationary, "\(file) \(kind) bei \(Int(range.lowerBound)) s noch in Auto-Pause")
        }
    }

    /// Profil „Technik“ (Sensoren im Lift aus): Die Bewegungssensoren laufen schon, sobald es an der
    /// Bergstation nicht mehr steigt, also spätestens 4 s nach Beginn der Abfahrt – nicht erst nach dem
    /// Wechsel auf „Fahrt“ (8 s ohne Steigen). Im Lift selbst bleiben sie aus.
    @Test(arguments: replays)
    func motionStartsAtTheTopOfTheLift(file: String) async throws {
        let log = try await load(file)
        var settings = PowerSettings()
        settings.profile = .technique
        #expect(!settings.plan().motionInLift)
        var policy = PowerPolicy(settings: settings)
        var active: [(offset: TimeInterval, on: Bool)] = []
        for e in log.entries {
            _ = policy.process(e.event)
            if active.last?.on != policy.motionActive { active.append((e.offset, policy.motionActive)) }
        }
        func on(at t: TimeInterval) -> Bool { active.last { $0.offset <= t }?.on ?? false }
        let parts = intervals(log)
        var checked = 0
        for (prev, run) in zip(parts, parts.dropFirst()) where prev.kind == .lift && run.kind == .run
            && prev.range.upperBound - prev.range.lowerBound > 120 {
            #expect(on(at: run.range.lowerBound + 4), "\(file) Abfahrt bei \(Int(run.range.lowerBound)) s ohne Sensoren")
            let inner = stride(from: prev.range.lowerBound + 45, to: prev.range.upperBound - 15, by: 5)
            #expect(inner.filter { on(at: $0) }.count <= 1, "\(file) Sensoren im Lift bei \(Int(prev.range.lowerBound)) s")
            checked += 1
        }
        #expect(checked > 0)
    }

    @Test func autoPauseOffNeverThrottlesStillstand() async throws {
        let log = try await load("ischgl_synthetic_day.skireplay")
        var settings = PowerSettings.standard
        settings.autoPause = false
        #expect(!timeline(log, settings: settings).contains { $0.state == .stationary })
    }

    @Test func profilesSetTheRightRates() {
        var s = PowerSettings.standard
        #expect(PowerPolicy.configuration(for: .moving, settings: s) == .balanced)
        #expect(PowerPolicy.configuration(for: .lift, settings: s).accuracy == .hundredMeters)
        s.profile = .batterySaver
        #expect(PowerPolicy.configuration(for: .moving, settings: s) == .batterySaver)
        #expect(PowerPolicy.configuration(for: .stationary, settings: s).distanceFilter == 200)
        s.profile = .precise
        #expect(PowerPolicy.configuration(for: .moving, settings: s).distanceFilter == 0)
        s.throttleInLift = false
        #expect(PowerPolicy.configuration(for: .lift, settings: s) == .precise)
        s.profile = .custom
        s.customAccuracy = .tenMeters
        s.customDistanceFilter = 8
        #expect(PowerPolicy.configuration(for: .moving, settings: s) == LocationConfiguration(accuracy: .tenMeters, distanceFilter: 8))
    }

    @Test func distanceGateMeasuresFromTheLastPassedPoint() {
        var gate = DistanceGate()
        let start = GeoPoint(latitude: 46.98, longitude: 10.32)
        func at(_ m: Double) -> GeoPoint { GeoMath.destination(from: start, bearing: 90, distance: m) }
        // 45 m zählt ab 0 m, nicht ab dem verworfenen Punkt bei 30 m
        let passed = [0.0, 30, 45, 60, 80].filter { gate.passes(at($0), minimum: 50) }
        #expect(passed == [0, 60])
        let whileRiding = gate.passes(at(81), minimum: 0)
        #expect(whileRiding)
    }

    /// Mit Akku-Sparer liefert das echte GPS weniger Punkte. Der `DistanceGate` ist derselbe wie in `LiveLocationSource`:
    /// Die Erkennung muss trotzdem dieselben Abfahrten und Liftfahrten finden.
    /// Auch mit ausgeschaltetem Barometer (Höhe nur aus dem GPS).
    @Test(arguments: replays, [true, false])
    func detectionSurvivesThrottledGPS(file: String, usesBarometer: Bool) async throws {
        let log = try await load(file)
        let expected = try #require(log.header.expected)
        var settings = PowerSettings.standard
        settings.profile = .batterySaver
        var policy = PowerPolicy(settings: settings)
        var engine = TrackingEngine()
        policy.tuning.vertical.usesBarometer = usesBarometer
        engine.tuning.vertical.usesBarometer = usesBarometer
        var gate = DistanceGate()
        var kept = 0, total = 0
        for entry in log.entries {
            _ = policy.process(entry.event)
            if case .location(let r) = entry.event {
                total += 1
                guard gate.passes(r.coordinate, minimum: policy.configuration.distanceFilter) else { continue }
                kept += 1
            }
            _ = engine.process(entry.event)
        }
        let points = engine.drainPoints()
        let segments = DayAnalyzer.liveSegments(points)
        let summary = DaySummary(segments: segments)

        print(file, "GPS-Punkte behalten:", kept, "von", total)
        #expect(kept < total)
        #expect(summary.runs.count == expected.runs)
        #expect(summary.lifts.count == expected.lifts)
    }

    /// Ende zu Ende: Die Aufzeichnung setzt die Raten an der Quelle (Replay protokolliert sie).
    @Test func trackingServiceAppliesPolicyToSource() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let log = try await load("ischgl_synthetic_day.skireplay")
        let source = ReplaySensorSource(log: log, speed: .infinity)
        let service = TrackingService(repository: repo) { [source] }
        var settings = PowerSettings.standard
        settings.profile = .batterySaver
        service.powerSettings = { settings }
        await service.start()
        #expect(service.locationConfiguration == .batterySaver)
        for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        let used = Set(source.configurationLog.map(\.configuration))
        #expect(used.contains(.batterySaver))
        #expect(used.contains(PowerPolicy.configuration(for: .lift, settings: settings)))
        #expect(used.contains(PowerPolicy.configuration(for: .stationary, settings: settings)))
    }

    // MARK: Automatik

    @Test func autoStopRule() {
        var rule = AutoStopRule()
        rule.calendar = Calendar(identifier: .gregorian)
        rule.calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        func at(_ h: Int, _ m: Int = 0) -> Date {
            rule.calendar.date(from: DateComponents(year: 2026, month: 1, day: 17, hour: h, minute: m))!
        }
        // Mittagspause, eine Stunde Ruhe: kein Stopp vor 15 Uhr
        #expect(rule.shouldStop(now: at(13), lastMovement: at(12), leftResortAt: nil) == nil)
        #expect(rule.shouldStop(now: at(16), lastMovement: at(15, 10), leftResortAt: nil) == .idleInAfternoon)
        #expect(rule.shouldStop(now: at(16), lastMovement: at(15, 40), leftResortAt: nil) == nil)
        #expect(rule.shouldStop(now: at(11), lastMovement: at(11), leftResortAt: at(10, 30)) == .leftResort)
        #expect(rule.shouldStop(now: at(11), lastMovement: at(11), leftResortAt: at(10, 50)) == nil)
    }

    /// Nach der Hütte ohne Barometer: Grobe Ortungen ohne Tempo wecken über den Ort, Zittern in der Hütte nicht.
    @Test func coarseFixesWithoutSpeedWakeFromAPause() {
        var tuning = PowerPolicy.Tuning()
        tuning.vertical.usesBarometer = false
        var policy = PowerPolicy(tuning: tuning)
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000), hut = GeoPoint(latitude: 46.98, longitude: 10.32)
        func fix(_ s: Double, _ meters: Double, accuracy: Double, speed: Double?) -> SensorEvent {
            .location(LocationReading(timestamp: t0 + s, coordinate: GeoMath.destination(from: hut, bearing: 90, distance: meters),
                                      altitude: 2300, horizontalAccuracy: accuracy, verticalAccuracy: 8, speed: speed))
        }
        for s in 0...130 { _ = policy.process(fix(Double(s), 0, accuracy: 6, speed: 0)) }
        #expect(policy.state == .stationary)
        _ = policy.process(fix(600, 70, accuracy: 100, speed: nil))   // Zittern: näher als die gemeldete Genauigkeit
        #expect(policy.state == .stationary)
        _ = policy.process(fix(900, 120, accuracy: 65, speed: nil))
        #expect(policy.state == .moving)
    }

    /// Späte Hütte: Der Tag läuft weiter bis zur Talabfahrt.
    @Test func longBreakOnTheMountainDoesNotEndTheDay() throws {
        var rule = AutoStopRule()
        rule.calendar = Calendar(identifier: .gregorian)
        rule.calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        func at(_ h: Int, _ m: Int = 0) -> Date {
            rule.calendar.date(from: DateComponents(year: 2026, month: 1, day: 17, hour: h, minute: m))!
        }
        #expect(rule.shouldStop(now: at(15), lastMovement: at(14, 10), leftResortAt: nil, onMountain: true) == nil)
        #expect(rule.shouldStop(now: at(15), lastMovement: at(14, 10), leftResortAt: nil, onMountain: false) == .idleInAfternoon)
        #expect(rule.shouldStop(now: at(19), lastMovement: at(16), leftResortAt: nil, onMountain: true) == .idleInAfternoon)

        let level = ValleyLevel(resort: try ResortLoader().load("ischgl"))
        #expect(level.stations.count == 5)
        #expect(level.isOnMountain(GeoPoint(latitude: 46.983, longitude: 10.32), altitude: 2320))      // Idalp
        #expect(!level.isOnMountain(GeoPoint(latitude: 47.012, longitude: 10.293), altitude: 1380))    // Ischgl
        #expect(!level.isOnMountain(GeoPoint(latitude: 46.944, longitude: 10.358), altitude: 1845))    // Samnaun Dorf
    }

    /// Vergessener Tag: endet am Abend auch ohne Auto-Stopp, eine lange Mittagspause nie.
    @Test func forgottenDayEndsInTheEvening() {
        var rule = AutoStopRule()
        rule.calendar = Calendar(identifier: .gregorian)
        rule.calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        func at(_ day: Int, _ h: Int) -> Date {
            rule.calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: h))!
        }
        #expect(!rule.isForgotten(now: at(17, 15), lastMovement: at(17, 10)))
        #expect(!rule.isForgotten(now: at(17, 19), lastMovement: at(17, 16)))
        #expect(rule.isForgotten(now: at(17, 21), lastMovement: at(17, 17)))
        #expect(rule.isForgotten(now: at(18, 1), lastMovement: at(17, 20)))
    }

    @Test func resortRegionCoversIschglButNotLandeck() throws {
        let resort = try ResortLoader().load("ischgl")
        let region = try #require(ResortRegion.around(resort.manifest))
        #expect(region.contains(GeoPoint(latitude: 47.012, longitude: 10.293)))   // Ischgl Ort
        #expect(region.contains(GeoPoint(latitude: 46.983, longitude: 10.32)))    // Idalp
        #expect(region.contains(GeoPoint(latitude: 46.944, longitude: 10.358)))   // Samnaun
        #expect(!region.contains(GeoPoint(latitude: 47.14, longitude: 10.567)))   // Landeck
    }

    @Test func batteryStatsAverageAndIgnoreCharging() {
        var stats = BatteryStats()
        stats.record(profile: .balanced, from: 0.9, to: 0.8, duration: 7200)   // 10 % in 2 h
        stats.record(profile: .balanced, from: 0.8, to: 0.85, duration: 3600)  // geladen: ignorieren
        stats.record(profile: .balanced, from: 0.8, to: 0.74, duration: 3600)  // 6 % in 1 h
        #expect(abs(stats.perHour(.balanced)! - 16.0 / 3) < 0.001)
        #expect(stats.perHour(.batterySaver) == nil)
    }

    @Test func autoStartZonesAreLeftEveryEvening() throws {
        let resort = try ResortLoader().load("ischgl")
        let zones = AutoStartRule.zones(for: resort)
        #expect(zones.count { $0.id.contains(".valley.") } == 5)
        #expect(zones.count { $0.id.contains(".hub.") } == 2)
        #expect(zones.count <= 20)
        // Ischgl Ortsmitte: kein Drehkreuz und nicht die ganze Fläche
        let village = GeoPoint(latitude: 47.0125, longitude: 10.2925)
        #expect(!zones.contains { $0.id.contains(".hub.") && $0.contains(village) })
        let idalp = try #require(resort.lift(forGroup: "lift:B1")?.line.first)
        #expect(zones.contains { $0.contains(idalp) })
    }

    @Test func autoStartTriggersOncePerDayInTheMorning() {
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))! }
        let rule = AutoStartRule()
        #expect(rule.shouldTrigger(at: at(5, 9), lastTrigger: at(4, 9), lastDayStart: at(4, 9)))
        #expect(!rule.shouldTrigger(at: at(5, 9), lastTrigger: at(5, 8), lastDayStart: nil))
        #expect(!rule.shouldTrigger(at: at(5, 13), lastTrigger: nil, lastDayStart: at(5, 9)))
        #expect(!rule.shouldTrigger(at: at(5, 20), lastTrigger: nil, lastDayStart: nil))
    }
}
