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

    /// Mit Akku-Sparer liefert das echte GPS weniger Punkte. Hier wird der `distanceFilter` nachgebildet:
    /// Die Erkennung muss trotzdem dieselben Abfahrten und Liftfahrten finden.
    @Test(arguments: replays)
    func detectionSurvivesThrottledGPS(file: String) async throws {
        let log = try await load(file)
        let expected = try #require(log.header.expected)
        var settings = PowerSettings.standard
        settings.profile = .batterySaver
        var policy = PowerPolicy(settings: settings)
        var engine = TrackingEngine()
        var lastDelivered: GeoPoint?
        var kept = 0, total = 0
        for entry in log.entries {
            _ = policy.process(entry.event)
            if case .location(let r) = entry.event {
                total += 1
                let filter = policy.configuration.distanceFilter
                if let last = lastDelivered, GeoMath.distance(last, r.coordinate) < filter { continue }
                lastDelivered = r.coordinate
                kept += 1
            }
            _ = engine.process(entry.event)
        }
        let points = engine.drainPoints()
        let segments = SegmentDetector.detect(points)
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
}

