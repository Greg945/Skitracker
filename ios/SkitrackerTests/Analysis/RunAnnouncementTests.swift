import Foundation
import Testing
@testable import Skitracker

struct RunAnnouncementTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func segment(_ kind: SegmentKind, _ from: Double, _ to: Double, distance: Double = 0, down: Double = 0, up: Double = 0,
                         max: Double = 5) -> Segment {
        var s = Segment(kind: kind, start: t0 + from, end: t0 + to, startIndex: Int(from), endIndex: Int(to))
        s.distance = distance; s.descent = down; s.ascent = up; s.maxSpeed = max
        return s
    }

    @Test func announcesTheRunBeforeTheLift() throws {
        let first = segment(.run, 0, 300, distance: 4230, down: 618, max: 18)
        let lift = segment(.lift, 300, 700, up: 600)
        let a = try #require(RunAnnouncement.latest(in: [first, lift]))
        #expect(a.start == t0)
        #expect(a.text == "Abfahrt 1: 4,2 Kilometer, 620 Höhenmeter, Spitze 65 Kilometer pro Stunde.")

        let second = segment(.run, 700, 900, distance: 780, down: 150, max: 20)
        let b = try #require(RunAnnouncement.latest(in: [first, lift, second, segment(.lift, 900, 1000, up: 80)]))
        #expect(b.text == "Abfahrt 2: 800 Meter, 150 Höhenmeter, Spitze 72 Kilometer pro Stunde. Deine schnellste heute.")
    }

    /// Siri: Wer gerade fährt, bekommt die Abfahrt davor.
    @Test func lastFinishedRunSkipsTheCurrentOne() {
        let first = segment(.run, 0, 300, distance: 4230, down: 618, max: 18), lift = segment(.lift, 300, 700, up: 600)
        let current = segment(.run, 700, 760, distance: 500, down: 90, max: 22)
        let text = "Abfahrt 1: 4,2 Kilometer, 620 Höhenmeter, Spitze 65 Kilometer pro Stunde."
        #expect(RunAnnouncement.lastFinished(in: [first, lift]) == text)
        #expect(RunAnnouncement.lastFinished(in: [first, lift, current]) == text)
        #expect(RunAnnouncement.lastFinished(in: [current]) == nil)
        #expect(RunAnnouncement.lastFinished(in: []) == nil)
    }

    @Test func staysQuietWhenThereIsNothingNew() {
        let run = segment(.run, 0, 300, distance: 4230, down: 618, max: 18)
        let lift = segment(.lift, 300, 700, up: 600)
        #expect(RunAnnouncement.latest(in: [run]) == nil)
        #expect(RunAnnouncement.latest(in: [run, lift, segment(.walk, 700, 760), segment(.lift, 760, 1000, up: 200)]) == nil)
        #expect(RunAnnouncement.latest(in: [run, segment(.lift, 300, 700, down: 600)]) == nil)   // Bahn ins Tal
        #expect(RunAnnouncement.latest(in: [segment(.run, 0, 30, distance: 90, down: 12), lift]) == nil)
    }
}
