import Foundation
import Testing
@testable import Skitracker

/// Signatur-Ablauf und Tag-Replay (Phase 6).
struct ProvisioningProfileTests {
    static let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
    <key>Name</key><string>iOS Team Provisioning Profile: *</string>
    <key>TeamName</key><string>Greg</string>
    <key>CreationDate</key><date>2026-12-01T10:00:00Z</date>
    <key>ExpirationDate</key><date>2026-12-08T10:00:00Z</date>
    </dict></plist>
    """

    /// Wie in der echten Datei: Binärdaten der CMS-Signatur vor und nach der Plist.
    private var blob: Data {
        var d = Data([0x30, 0x82, 0x1f, 0x00, 0x06, 0x09, 0xff, 0x3c])
        d.append(Data(Self.plist.utf8))
        d.append(Data([0xa0, 0x82, 0x0d, 0x3c, 0x2f, 0x00]))
        return d
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return c
    }

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test func parsesExpirationOutOfSignedBlob() throws {
        let profile = try #require(ProvisioningProfile(data: blob))
        #expect(profile.teamName == "Greg")
        #expect(profile.expirationDate == ISO8601DateFormatter().date(from: "2026-12-08T10:00:00Z"))
        #expect(profile.creationDate != nil)
    }

    @Test func rejectsGarbage() {
        #expect(ProvisioningProfile(data: Data("kein profil".utf8)) == nil)
        #expect(ProvisioningProfile(data: Data()) == nil)
    }

    @Test func warnsTwoDaysAhead() throws {
        let profile = try #require(ProvisioningProfile(data: blob))
        #expect(profile.daysLeft(now: date(2), calendar: calendar) == 6)
        #expect(!profile.needsWarning(now: date(5), calendar: calendar))
        #expect(profile.needsWarning(now: date(6), calendar: calendar))
        #expect(profile.daysLeft(now: date(8, 8), calendar: calendar) == 0)
        #expect(profile.daysLeft(now: date(9), calendar: calendar) == -1)
    }
}

struct DayTimelineTests {
    private let points: [TrackPoint] = (0..<10).map {
        TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: Double($0) * 10),
                   coordinate: GeoPoint(latitude: 47, longitude: 10), altitude: 2000, speed: 5, horizontalAccuracy: 5)
    }

    @Test func findsPointAtTime() {
        func t(_ s: Double) -> Date { Date(timeIntervalSinceReferenceDate: s) }
        #expect(DayTimeline.index(at: t(-5), in: points) == 0)
        #expect(DayTimeline.index(at: t(0), in: points) == 0)
        #expect(DayTimeline.index(at: t(35), in: points) == 3)
        #expect(DayTimeline.index(at: t(40), in: points) == 4)
        #expect(DayTimeline.index(at: t(1000), in: points) == 9)
        #expect(DayTimeline.index(at: t(5), in: []) == 0)
    }

    @Test func findsSegmentOfPoint() {
        let s = [Segment(kind: .lift, start: .now, end: .now, startIndex: 0, endIndex: 3),
                 Segment(kind: .run, start: .now, end: .now, startIndex: 4, endIndex: 7),
                 Segment(kind: .pause, start: .now, end: .now, startIndex: 9, endIndex: 9)]
        #expect(DayTimeline.segment(containing: 2, in: s)?.kind == .lift)
        #expect(DayTimeline.segment(containing: 4, in: s)?.kind == .run)
        #expect(DayTimeline.segment(containing: 8, in: s) == nil)
        #expect(DayTimeline.segment(containing: 9, in: s)?.kind == .pause)
        #expect(DayTimeline.segment(containing: 1, in: []) == nil)
    }
}
