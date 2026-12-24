import Foundation
import Testing
@testable import Skitracker

struct RecordingQualityTests {
    private func day() -> (points: [TrackPoint], segments: [Segment]) {
        var b = SegmentDetectorTests.Builder()
        b.lift(); b.run(); b.stand(60)
        return (b.points, SegmentDetector.detect(b.points))
    }

    @Test func steadyRecordingIsGood() {
        let d = day()
        let q = RecordingQuality(points: d.points, segments: d.segments)
        #expect(q.fixes == d.points.count)
        #expect(q.horizontal?.median == 5)
        #expect(q.gaps.isEmpty)
        #expect(q.runCoverage == 1)
        #expect(q.rating == .good)
        // 54 km/h → Stufe 50
        #expect(q.speedBins.max { $0.seconds < $1.seconds }?.from == 50)
    }

    @Test func missingFixesInARunAreAGap() throws {
        var d = day()
        let run = try #require(d.segments.first { $0.kind == .run })
        d.points.removeSubrange(run.startIndex + 40..<run.startIndex + 70)
        let segments = SegmentDetector.detect(d.points)
        let gap = try #require(RecordingQuality(points: d.points, segments: segments).gaps.first)
        #expect(gap.kind == .run)
        #expect(abs(gap.duration - 31) < 0.01)
        #expect(abs(gap.distance - 31 * 15) < 5)
    }

    @Test func topSpeedIsCheckedAgainstPositions() throws {
        var d = day()
        let good = try #require(TopSpeedCheck.all(points: d.points, segments: d.segments).first)
        #expect(good.number == 1 && good.verdict == .confirmed)
        #expect(abs(try #require(good.positions) - (try #require(good.doppler))) < 1)

        // 3 s lang 36 km/h zu viel, die Orte laufen normal weiter
        let run = try #require(d.segments.firstIndex { $0.kind == .run })
        let middle = (d.segments[run].startIndex + d.segments[run].endIndex) / 2
        for i in middle - 1...middle + 1 { d.points[i].speed += 10 }
        d.segments[run].maxSpeed = 25
        let bad = try #require(TopSpeedCheck.all(points: d.points, segments: d.segments).first)
        #expect(bad.verdict == .tooFast)
        #expect(bad.time == d.points[middle].timestamp)

        // Nur die drei Punkte der Spitze, davor und danach ein Loch: kein Urteil
        d.points.removeSubrange(middle + 2..<middle + 8)
        d.points.removeSubrange(middle - 6..<middle - 1)
        d.segments[run].endIndex -= 11
        #expect(TopSpeedCheck.check(d.segments[run], number: 1, points: d.points).verdict == .unknown)
    }

    @Test func exportsHaveOneRowPerPointAndSegment() {
        let d = day()
        func rows(_ e: DayExport) -> [Substring] { String(decoding: e.data(points: d.points, segments: d.segments), as: UTF8.self).split(separator: "\n") }
        #expect(rows(.points).count == d.points.count + 1)
        #expect(rows(.segments).count == d.segments.count + 1)
        #expect(Set(rows(.points).map { $0.count { $0 == "," } }).count == 1)
        #expect(rows(.gpx).count { $0.hasPrefix("<trkpt") } == d.points.count)
    }

    @MainActor @Test func logLinesRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "log-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = RecordingLog(directory: dir)
        log.add(.gps, "Lücke 20 s\nin Fahrt")
        log.add(.day, "beendet")
        let lines = RecordingLog.lines(of: try #require(log.files().first).url)
        #expect(lines.map(\.tag) == ["GPS", "TAG"])
        #expect(lines.first?.text == "Lücke 20 s in Fahrt")
    }

    /// Alte Berichte von iOS verschwinden, frische und fremde Dateien bleiben.
    @Test func cleansUpOldSystemReports() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Int(Date.now.timeIntervalSince1970)
        let old = "Messwerte_\(now - 61 * 86_400)_0.json", fresh = "Diagnose_\(now - 3600)_1.json", other = "Notizen_1_0.json"
        for name in [old, fresh, other] { try Data("{}".utf8).write(to: dir.appending(path: name)) }
        _ = RecordingLog(directory: dir)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)) == [fresh, other])
    }
}
