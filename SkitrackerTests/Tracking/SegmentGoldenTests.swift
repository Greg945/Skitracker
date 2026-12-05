import Foundation
import Testing
@testable import Skitracker

/// Golden-Test der Abschnitts-Erkennung: Jeder mitgelieferte Replay-Tag muss genau so viele
/// Abfahrten und Liftfahrten ergeben wie im Header steht, und sie müssen zeitlich zu den
/// Soll-Abschnitten („truth“) passen.
@MainActor
struct SegmentGoldenTests {
    nonisolated static let replays = ["ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay"]

    private func detect(_ file: String) async throws -> (segments: [Segment], log: ReplayLog, points: [TrackPoint]) {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var engine = TrackingEngine()
        for entry in log.entries { engine.process(entry.event) }
        let points = engine.drainPoints()
        return (SegmentDetector.detect(points), log, points)
    }

    /// Soll-Abschnitte einer Art als Zeiträume.
    private func truthIntervals(_ log: ReplayLog, _ kind: SegmentKind) -> [ClosedRange<Date>] {
        let start = log.header.startDate
        let markers = log.truth
        return markers.indices.compactMap { i in
            guard markers[i].kind == kind else { return nil }
            let end = i + 1 < markers.count ? markers[i + 1].offset : log.duration
            return start.addingTimeInterval(markers[i].offset)...start.addingTimeInterval(end)
        }
    }

    @Test(arguments: replays)
    func countsMatchExactly(file: String) async throws {
        let (segments, log, _) = try await detect(file)
        let expected = try #require(log.header.expected)
        let summary = DaySummary(segments: segments)
        for s in segments {
            print(file, s.kind, Int(s.start.timeIntervalSince(log.header.startDate)), Int(s.duration),
                  "↓", Int(s.descent), "↑", Int(s.ascent), "max", Int(s.maxSpeed * 3.6))
        }
        #expect(summary.runs.count == expected.runs)
        #expect(summary.lifts.count == expected.lifts)
    }

    @Test(arguments: replays)
    func boundariesMatchTruth(file: String) async throws {
        let (segments, log, _) = try await detect(file)
        for kind in [SegmentKind.run, .lift] {
            let truth = truthIntervals(log, kind)
            let found = segments.filter { $0.kind == kind }
            guard truth.count == found.count else { continue }   // Anzahl prüft der andere Test
            for (t, s) in zip(truth, found) {
                #expect(abs(s.start.timeIntervalSince(t.lowerBound)) < 30, "\(kind) Start \(s.start) vs \(t.lowerBound)")
                #expect(abs(s.end.timeIntervalSince(t.upperBound)) < 30, "\(kind) Ende \(s.end) vs \(t.upperBound)")
            }
        }
    }

    @Test(arguments: replays)
    func segmentsCoverTheDayWithoutOverlap(file: String) async throws {
        let (segments, _, points) = try await detect(file)
        #expect(segments.first?.startIndex == 0)
        #expect(segments.last?.endIndex == points.count - 1)
        #expect(zip(segments, segments.dropFirst()).allSatisfy { $0.endIndex + 1 == $1.startIndex && $0.kind != $1.kind })
    }

    @Test(arguments: replays)
    func runStatisticsAddUp(file: String) async throws {
        let (segments, log, _) = try await detect(file)
        let expected = try #require(log.header.expected)
        let summary = DaySummary(segments: segments)
        let descent = summary.runs.map(\.descent).reduce(0, +)
        // Fast das ganze Gefälle des Tages liegt in Abfahrten.
        #expect(descent > expected.descent * 0.9)
        // Abschnitte rechnen mit der geglätteten Punkt-Geschwindigkeit, daher etwas mehr Spielraum.
        #expect(abs(summary.runs.map(\.maxSpeed).max()! - expected.maxSpeed) / expected.maxSpeed < 0.15)
        #expect(summary.lifts.allSatisfy { $0.ascent > 100 })
        // Die lange Mittagspause ist kein Anstehen.
        #expect(segments.filter { $0.kind == .queue }.allSatisfy { $0.duration < 20 * 60 })
        #expect(segments.contains { $0.kind == .pause && $0.duration > 25 * 60 })
    }
}
