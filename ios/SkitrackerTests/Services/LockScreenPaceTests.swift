import Testing
@testable import Skitracker

/// Takt der Anzeige auf dem Sperrbildschirm.
struct LockScreenPaceTests {
    private let pace = LockScreenPace()
    private func value(_ speed: Int, _ activity: String = "run", max: Int = 60) -> LockScreenPace.Value {
        .init(speed: speed, maxSpeed: max, isRun: activity == "run", activity: activity)
    }

    @Test func onTheRunEveryVisibleChangeCounts() {
        #expect(pace.shouldUpdate(from: nil, to: value(40), elapsed: 0))
        #expect(pace.shouldUpdate(from: value(40), to: value(44), elapsed: 3))
        #expect(!pace.shouldUpdate(from: value(40), to: value(41), elapsed: 3))
        #expect(!pace.shouldUpdate(from: value(40), to: value(60), elapsed: 1))
        #expect(pace.shouldUpdate(from: value(1), to: value(0), elapsed: 3))
    }

    @Test func liftAndPauseAreQuiet() {
        #expect(!pace.shouldUpdate(from: value(18, "lift"), to: value(21, "lift"), elapsed: 3))
        #expect(pace.shouldUpdate(from: value(18, "lift"), to: value(21, "lift"), elapsed: 21))
        #expect(!pace.shouldUpdate(from: value(0, "pause"), to: value(0, "pause"), elapsed: 30))
        #expect(pace.shouldUpdate(from: value(0, "pause"), to: value(0, "pause"), elapsed: 45))
    }

    @Test func changesOfActivityAndRecordsComeAtOnce() {
        #expect(pace.shouldUpdate(from: value(18, "lift"), to: value(18, "run"), elapsed: 3))
        #expect(pace.shouldUpdate(from: value(60, max: 60), to: value(61, max: 61), elapsed: 3))
        var asked = value(18, "lift")
        asked.rating = "piste:13 0"
        #expect(pace.shouldUpdate(from: value(18, "lift"), to: asked, elapsed: 3))
    }

    /// Eine Liftfahrt von 8 Minuten mit schwankendem Tempo braucht höchstens drei Meldungen pro Minute.
    @Test func aLiftRideCostsFewUpdates() {
        var last: LockScreenPace.Value?, since = 0.0, count = 0
        for i in 0..<160 {
            let v = value(17 + i % 4, "lift")
            if pace.shouldUpdate(from: last, to: v, elapsed: since) { last = v; since = 0; count += 1 }
            since += 3
        }
        #expect(count <= 24)
        #expect(pace.shouldRenew(age: 5 * 3600) && !pace.shouldRenew(age: 3600))
    }
}
