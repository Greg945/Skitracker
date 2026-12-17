import Foundation
import Testing
@testable import Skitracker

/// Genauigkeitsprofile als `SensorPlan` (FUSION_PLAN 3, Phase 1).
struct SensorPlanTests {
    @Test func oldSettingsWithPreciseStillDecode() throws {
        let old = #"{"profile":"precise","throttleInLift":true,"autoPause":false,"customAccuracy":"best","customDistanceFilter":7,"motionAnalysis":false}"#
        let s = try JSONDecoder().decode(PowerSettings.self, from: Data(old.utf8))
        #expect(s.profile == .precise)
        #expect(s.customPlan == nil)
        #expect(s.maximumForDay == nil)
        #expect(!s.autoSave.isEnabled)
        let plan = s.plan(for: .precise)
        #expect(plan.motion == .maximum)          // „Maximal“ ignoriert den Technik-Schalter
        #expect(!plan.autoPause)                  // Auto-Pause aus bleibt aus
    }

    @Test func unknownProfileFallsBackToBalanced() throws {
        let json = #"{"profile":"turbo"}"#
        let s = try JSONDecoder().decode(PowerSettings.self, from: Data(json.utf8))
        #expect(s.profile == .balanced)
    }

    @Test(arguments: PowerProfile.allCases)
    func planRoundTrips(profile: PowerProfile) throws {
        var s = PowerSettings()
        s.profile = profile
        s.customPlan = profile == .custom ? SensorPlan.template(.technique) : nil
        s.maximumForDay = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let back = try JSONDecoder().decode(PowerSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        #expect(back.plan(for: profile) == s.plan(for: profile))
    }

    @Test func keepForeverSurvivesEncoding() throws {
        let plan = SensorPlan.template(.precise)
        #expect(plan.keepRawDays == nil)
        let back = try JSONDecoder().decode(SensorPlan.self, from: JSONEncoder().encode(plan))
        #expect(back.keepRawDays == nil)
        #expect(SensorPlan.template(.technique).keepRawDays == 14)
    }

    /// Tabelle FUSION_PLAN 3.3 je Vorlage und Zustand.
    @Test func templatesMatchThePlan() {
        let s = PowerSettings()
        func c(_ p: PowerProfile, _ st: PowerPolicy.State) -> LocationConfiguration { s.plan(for: p).configuration(for: st) }
        #expect(c(.batterySaver, .moving) == .batterySaver)
        #expect(c(.batterySaver, .lift) == LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 80))
        #expect(c(.batterySaver, .stationary) == LocationConfiguration(accuracy: .hundredMeters, distanceFilter: 200))
        #expect(c(.balanced, .moving) == .balanced)
        #expect(c(.balanced, .lift) == .idle)
        #expect(c(.technique, .moving) == LocationConfiguration(accuracy: .best, distanceFilter: 0))
        #expect(c(.technique, .lift) == .idle)
        #expect(c(.precise, .moving) == .precise)
        #expect(c(.precise, .lift) == .precise)       // keine Drosselung im Lift
        #expect(c(.precise, .stationary) == .idle)

        #expect(s.plan(for: .batterySaver).motion == .off)
        #expect(s.plan(for: .balanced).motion == .basic)
        #expect(s.plan(for: .technique).motion == .technique)
        #expect(s.plan(for: .precise).motion == .maximum)
        #expect(s.plan(for: .technique).fusionEnabled)
        #expect(!s.plan(for: .balanced).fusionEnabled)
        #expect(SensorPlan.MotionLevel.maximum.sampleRate == 100)
        #expect(SensorPlan.MotionLevel.technique.storesRaw && !SensorPlan.MotionLevel.basic.storesRaw)
    }

    @Test func motionRunsOnlyWhereThePlanSays() {
        let balanced = SensorPlan.template(.balanced)
        #expect(balanced.motionActive(in: .moving))
        #expect(!balanced.motionActive(in: .lift))
        let maximum = SensorPlan.template(.precise)
        #expect(maximum.motionActive(in: .lift) && maximum.motionActive(in: .stationary))
        #expect(!SensorPlan.template(.batterySaver).motionActive(in: .moving))
    }

    @Test func motionSwitchOnlyAffectsBalanced() {
        var s = PowerSettings()
        s.motionAnalysis = false
        #expect(s.plan(for: .balanced).motion == .off)
        #expect(s.plan(for: .technique).motion == .technique)
    }

    @Test func maximumForTodayEndsWithTheDay() {
        var s = PowerSettings()
        s.profile = .balanced
        let morning = Date(timeIntervalSinceReferenceDate: 790_000_000)
        s.maximumForDay = morning
        #expect(s.activeProfile(at: morning.addingTimeInterval(3600)) == .precise)
        #expect(s.plan(at: morning).motion == .maximum)
        #expect(s.activeProfile(at: morning.addingTimeInterval(2 * 86_400)) == .balanced)
        #expect(PowerPolicy(settings: s).plan.motion == s.plan().motion)
    }

    @Test func customStartsFromLegacyFields() {
        var s = PowerSettings()
        s.profile = .custom
        s.customAccuracy = .tenMeters
        s.customDistanceFilter = 8
        #expect(s.plan().runGPS == LocationConfiguration(accuracy: .tenMeters, distanceFilter: 8))
        s.customPlan = SensorPlan.template(.precise)
        #expect(s.plan().motion == .maximum)
    }

    @Test func fingerprintIsStable() {
        let a = SensorPlan.template(.technique)
        var b = a
        #expect(a.fingerprint == b.fingerprint)
        b.motion = .maximum
        #expect(a.fingerprint != b.fingerprint)
    }

    @Test func rawSizeEstimate() {
        // 100 Hz × 44 Byte ≈ 16 MB pro Stunde (FUSION_PLAN 4.3)
        #expect(abs(SensorPlan.template(.precise).rawMegabytesPerHour - 15.8) < 0.2)
        #expect(SensorPlan.template(.balanced).rawMegabytesPerHour == 0)
    }
}
