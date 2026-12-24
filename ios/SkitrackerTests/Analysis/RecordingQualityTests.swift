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
}
