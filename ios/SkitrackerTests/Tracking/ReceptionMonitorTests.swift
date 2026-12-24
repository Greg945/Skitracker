import Foundation
import Testing
@testable import Skitracker

@MainActor
struct ReceptionMonitorTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func feed(_ monitor: inout ReceptionMonitor, _ accuracy: Double, _ seconds: Range<Int>, riding: Bool = true) {
        for s in seconds { monitor.add(accuracy: accuracy, at: t0 + Double(s), isRiding: riding) }
    }

    @Test func lastingPoorReceptionIsNoticedAndEnds() {
        var m = ReceptionMonitor()
        feed(&m, 40, 0..<60)
        #expect(m.poorAccuracy == nil)   // noch zu kurz
        feed(&m, 40, 60..<120)
        #expect(abs((m.poorAccuracy ?? 0) - 40) < 1)
        feed(&m, 5, 120..<150)
        #expect(m.poorAccuracy != nil)   // flackert nicht
        feed(&m, 5, 150..<300)
        #expect(m.poorAccuracy == nil)
    }

    @Test func shortDropoutsAndLiftsDoNotCount() {
        var m = ReceptionMonitor()
        feed(&m, 5, 0..<200)
        feed(&m, 65, 200..<215)
        #expect(m.poorAccuracy == nil)
        feed(&m, 65, 215..<900, riding: false)   // Gondel mit gedrosseltem GPS
        feed(&m, 6, 900..<950)
        #expect(m.poorAccuracy == nil)
    }

    @Test func invalidFixesCountAsPoor() {
        var m = ReceptionMonitor()
        feed(&m, -1, 0..<120)
        #expect(m.poorAccuracy != nil)
    }
}
