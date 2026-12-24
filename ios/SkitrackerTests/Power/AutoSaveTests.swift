import Foundation
import Testing
@testable import Skitracker

/// Akku je Plan, Fusion-Rechenzeit und „Automatisch sparen“ (FUSION_PLAN 3.5, 3.6, Phase 5).
struct AutoSaveTests {
    @Test func reasonFollowsBatteryAndLowPowerMode() {
        var auto = PowerSettings.AutoSave()
        #expect(!auto.isEnabled)
        #expect(auto.reason(battery: 0.05, lowPowerMode: true) == nil)
        auto.belowBatteryPercent = 20
        #expect(auto.reason(battery: 0.19, lowPowerMode: false) == .lowBattery(percent: 20))
        #expect(auto.reason(battery: 0.21, lowPowerMode: true) == nil)
        #expect(auto.reason(battery: nil, lowPowerMode: false) == nil)        // lädt / unbekannt
        auto.inLowPowerMode = true
        #expect(auto.reason(battery: 0.8, lowPowerMode: true) == .lowPowerMode)
    }

    @Test func savingUsesFallbackAndPausesMaximumToday() {
        var s = PowerSettings()
        s.profile = .technique
        s.maximumForDay = .now
        s.autoSave.fallbackProfile = .batterySaver
        let saving = s.saving()
        #expect(saving.activeProfile() == .batterySaver)
        #expect(saving.plan().motion == .off)
    }

    @Test func batteryStatsKeyedByPlanAndOldFormatReadable() throws {
        // Altes Format: entries nach PowerProfile (JSON-Liste aus Schlüssel und Wert)
        struct Old: Codable { var entries: [PowerProfile: BatteryStats.Entry] }
        let old = Old(entries: [.balanced: .init(hours: 2, percent: 10)])
        let stats = try JSONDecoder().decode(BatteryStats.self, from: JSONEncoder().encode(old))
        #expect(stats.perHour(.balanced) == 5)
        #expect(stats.fusionRuns == 0)

        var s = stats
        let planA = SensorPlan.template(.technique)
        var planB = planA
        planB.motion = .maximum
        s.record(key: BatteryStats.key(profile: .custom, plan: planA), from: 0.9, to: 0.8, duration: 3600)
        s.record(key: BatteryStats.key(profile: .custom, plan: planB), from: 0.9, to: 0.7, duration: 3600)
        #expect(abs((s.perHour(.custom, plan: planA) ?? 0) - 10) < 1e-9)
        #expect(abs((s.perHour(.custom, plan: planB) ?? 0) - 20) < 1e-9)
        #expect(s.perHour(.technique, plan: planA) == nil)         // Vorlagen nach Name
        s.recordFusion(seconds: 2)
        s.recordFusion(seconds: 4)
        #expect(s.averageFusionSeconds == 3)
        let back = try JSONDecoder().decode(BatteryStats.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }

    @Test func batteryOutlookBlendsTodayWithExperience() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let noon = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 12)))
        func make(_ level: Double, _ used: Double, _ hours: Double, _ learned: BatteryStats.Entry? = nil) -> BatteryOutlook? {
            .make(level: level, used: used, hours: hours, learned: learned, now: noon, calendar: calendar)
        }
        // Ohne Erfahrung erst nach 1 h und 3 %
        #expect(make(0.8, 5, 0.5) == nil)
        #expect(make(0.8, 0, 3) == nil)
        let today = try #require(make(0.7, 20, 2))   // 10 %/h, 60 % bis zur Reserve
        #expect(today.perHour == 10 && !today.isTooShort)
        #expect(today.lastsUntil == noon.addingTimeInterval(6 * 3600))
        #expect(try #require(make(0.4, 20, 2)).isTooShort)   // bis 15 Uhr
        // Erfahrung zählt höchstens 2 h: (10 + 2 · 5) / (1 + 2)
        let blended = try #require(make(0.7, 10, 1, .init(hours: 30, percent: 150)))
        #expect(abs(blended.perHour - 20.0 / 3) < 1e-9)
        // Gleich nach dem Start keine Warnung
        #expect(try #require(make(0.2, 0, 0.1, .init(hours: 30, percent: 300))).isTooShort == false)
    }

    @Test func batteryKeyFollowsActivePlan() {
        var s = PowerSettings()
        s.profile = .balanced
        #expect(s.batteryKey() == "balanced")
        s.maximumForDay = .now
        #expect(s.batteryKey() == "precise")
        s.maximumForDay = nil
        s.profile = .custom
        s.customPlan = SensorPlan.template(.technique)
        #expect(s.batteryKey().hasPrefix("custom:"))
    }

    /// Ende zu Ende: wenig Akku während der Aufnahme → Ersatzprofil an der Quelle, Grund sichtbar.
    @MainActor @Test func trackingSwitchesToFallbackOnLowBattery() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let source = ReplaySensorSource(log: log, speed: .infinity)
        let service = TrackingService(repository: repo) { [source] in [source] }
        var settings = PowerSettings.standard
        settings.profile = .precise
        settings.autoSave.belowBatteryPercent = 20
        service.powerSettings = { settings }
        service.deviceState = { (0.12, false) }
        await service.start()
        #expect(service.savingReason == .lowBattery(percent: 20))
        #expect(service.locationConfiguration == .batterySaver)
        for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!source.configurationLog.map(\.configuration).contains(.precise))
    }
}
