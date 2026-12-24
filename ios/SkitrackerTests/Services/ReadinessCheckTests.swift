import Foundation
import Testing
@testable import Skitracker

@MainActor
struct ReadinessCheckTests {
    private func level(_ topic: ReadinessCheck.Topic, _ change: (inout ReadinessCheck.Input) -> Void) -> ReadinessCheck.Level? {
        var input = ReadinessCheck.Input()
        change(&input)
        return ReadinessCheck(input).items.first { $0.topic == topic }?.level
    }

    @Test func everythingFineIsReady() {
        let check = ReadinessCheck(.init())
        #expect(check.worst == .good)
        #expect(check.items.map(\.topic) == ReadinessCheck.Topic.allCases)
    }

    @Test func whatStopsTheRecordingIsAProblem() {
        let denied = level(.location) { $0.location = .denied }
        let imprecise = level(.location) { $0.preciseLocation = false }
        let replay = level(.mode) { $0.replayMode = true }
        let walking = level(.mode) { $0.walkingTest = true }
        let full = level(.storage) { $0.freeSpace = 50_000_000 }
        let expired = level(.signature) { $0.signatureDays = 1 }
        #expect([denied, imprecise, replay, walking, full, expired] == Array(repeating: .problem, count: 6))
    }

    @Test func theRestIsOnlyAHint() {
        let once = level(.restart) { $0.location = .whenInUse }
        let soon = level(.signature) { $0.signatureDays = 2 }
        let half = level(.battery) { $0.battery = 0.5 }
        let charging = level(.battery) { $0.battery = 0.5; $0.isCharging = true }
        let silent = level(.notifications) { $0.notifications = false }
        #expect(once == .hint && soon == .hint && half == .hint && silent == .hint)
        #expect(charging == .good)
    }

    @Test func problemsComeFirst() {
        var input = ReadinessCheck.Input()
        input.needsExport = true
        input.signatureDays = -1
        let items = ReadinessCheck(input).items
        #expect(items.prefix(2).map(\.topic) == [.signature, .backup])
    }
}
