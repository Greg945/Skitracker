import Foundation
import Testing
@testable import Skitracker
struct NetTests {
    @Test func clock() async { let c = await ClockProbe.measure(host: "127.0.0.1", port: 8123); print("CLOCK", c as Any); #expect(abs((c?.offset ?? 0) - 3.5) < 0.05) 
        let none = await ClockProbe.measure(host: "127.0.0.1", port: 8124); #expect(none == nil) }
    @Test func helium() async throws {
        let f = URL(fileURLWithPath: "/tmp/v.mp4"); try Data(count: 5000).write(to: f)
        let r = try await HeliumClient(key: "k", base: "http://127.0.0.1:8099").analyze(video: f, chart: nil, data: RideData(), context: CoachContext(), duration: 5) { print("STEP", $0) }
        #expect(r.summary == "Gut")
        do { _ = try await HeliumClient(key: "bad", base: "http://127.0.0.1:8099").analyze(video: f, chart: nil, data: RideData(), context: CoachContext(), duration: 5) { _ in }; Issue.record("no error") } catch let e as HeliumError { print("ERR", e.message) }
    }
}
