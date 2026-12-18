import Foundation
import Testing
@testable import Skitracker

/// Testquelle, die eine feste Liste von Ereignissen liefert.
final class FixedSource: SensorSource {
    let name: String
    let isAvailable: Bool
    private let fixed: [SensorEvent]
    private(set) var stopCount = 0

    init(name: String, events: [SensorEvent], available: Bool = true) {
        self.name = name
        self.fixed = events
        self.isAvailable = available
    }

    func events() -> AsyncStream<SensorEvent> {
        AsyncStream { continuation in
            fixed.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }

    func stop() { stopCount += 1 }
}

@MainActor
struct SensorHubTests {
    private func altitude(_ v: Double) -> SensorEvent {
        .altitude(AltitudeReading(timestamp: .now, relativeAltitude: v, pressure: nil))
    }

    @Test func mergesAllAvailableSourcesAndFinishes() async {
        let a = FixedSource(name: "A", events: [altitude(1), altitude(2)])
        let b = FixedSource(name: "B", events: [altitude(3)])
        let off = FixedSource(name: "C", events: [altitude(99)], available: false)
        let hub = SensorHub(sources: [a, b, off])

        var values: [Double] = []
        for await event in hub.start() {
            if case .altitude(let r) = event { values.append(r.relativeAltitude) }
        }
        #expect(values.sorted() == [1, 2, 3])
    }

    @Test func stopStopsAllSources() {
        let a = FixedSource(name: "A", events: [])
        let hub = SensorHub(sources: [a])
        _ = hub.start()
        hub.stop()
        #expect(a.stopCount >= 1)
        #expect(!hub.isRunning)
    }
}
