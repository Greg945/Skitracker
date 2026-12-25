import Foundation
import Testing
@testable import Skitracker

struct DurationFormatTests {
    /// Eine Dauer darf neben einer Uhrzeit nicht wie eine zweite Uhrzeit aussehen.
    @Test func durationsHaveAUnit() {
        #expect(Format.duration(146) == "2:26 min")
        #expect(Format.duration(3909) == "1:05:09 h")
        #expect(Format.duration(3599.7) == "1:00:00 h")
        #expect(Format.timer(3909) == "1:05:09")
        #expect(Format.hoursMinutes(1244) == "21 min")
    }
}

struct ReleaseNotesTests {
    @Test func changesAreGroupedByVersion() throws {
        let releases = AppVersion.releases
        #expect(releases.first?.version == AppVersion.number)
        #expect(releases.reduce(0) { $0 + $1.changes.count } == AppVersion.changes.count)
        #expect(Set(releases.map(\.version)).count == releases.count)
        #expect(!(try #require(releases.first?.changes.first)).hasPrefix(AppVersion.number))
    }
}
