import Foundation
import Testing
@testable import Skitracker

/// Pisten- und Lift-Zuordnung mit dem echten Ischgl-Paket.
@MainActor
struct MapMatcherTests {
    private func resort() throws -> Resort { try ResortLoader().load("ischgl") }

    @Test func ischglPackageLoads() throws {
        let r = try resort()
        #expect(r.manifest.name.contains("Ischgl"))
        #expect(r.pistes.filter { !$0.isArea }.count > 250)
        #expect(r.lifts.count >= 40)
        #expect(r.lifts.contains { $0.name == "Idjochbahn" && $0.kind == .chairLift })
        // Silvrettabahn I und II sind eine Bahn mit zwei Sektionen.
        let silvretta = r.lifts.filter { $0.name?.hasPrefix("Silvrettabahn") == true }
        #expect(Set(silvretta.map(\.groupKey)).count == 1)
        #expect(r.title(forGroup: silvretta[0].groupKey) == "A1 Silvrettabahn")
        #expect(r.manifest.contains(GeoPoint(latitude: 46.985, longitude: 10.31)))   // Idalp
    }

    /// Punkte genau auf einer Liftlinie ergeben genau diesen Lift.
    @Test func pointsOnALiftMatchThatLift() throws {
        let r = try resort()
        let lift = try #require(r.lifts.first { $0.name == "Idjochbahn" })
        let points = stride(from: 0.0, through: 1.0, by: 0.01).map { f -> TrackPoint in
            let a = lift.line.first!, b = lift.line.last!
            return TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: f * 400),
                              coordinate: GeoPoint(latitude: a.latitude + (b.latitude - a.latitude) * f,
                                                   longitude: a.longitude + (b.longitude - a.longitude) * f),
                              altitude: 2300 + 460 * f, speed: 5, horizontalAccuracy: 5)
        }
        let matches = MapMatcher.lifts(of: r).match(points, range: 0...points.count - 1)
        #expect(matches.map(\.key) == [lift.groupKey])
    }

    /// Der Replay-Tag auf echten Pisten: jede Abfahrt bekommt die Soll-Pisten, jeder Lift den Soll-Lift.
    @Test func realDayMatchesTruth() async throws {
        let r = try resort()
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var engine = TrackingEngine()
        for entry in log.entries { engine.process(entry.event) }
        let points = engine.drainPoints()
        let analyzer = DayAnalyzer(resortFor: { _ in r })
        let result = analyzer.analyze(points)
        #expect(result.resortID == "ischgl")

        let truthRuns = log.truth.filter { $0.kind == .run }
        let truthLifts = log.truth.filter { $0.kind == .lift }
        let runs = result.segments.filter { $0.kind == .run }
        let lifts = result.segments.filter { $0.kind == .lift }
        try #require(runs.count == truthRuns.count)
        try #require(lifts.count == truthLifts.count)

        for (truth, lift) in zip(truthLifts, lifts) {
            print("Lift soll", truth.keys ?? [], "ist", lift.matches?.map(\.key) ?? [])
            #expect(lift.primaryKey == truth.keys?.first)
        }
        for (truth, run) in zip(truthRuns, runs) {
            let found = (run.matches ?? []).compactMap(\.key)
            print("Abfahrt soll", truth.keys ?? [], "ist", found,
                  (run.matches ?? []).map { "\($0.key ?? "–") \(Int($0.distance)) m" })
            // Alle Soll-Pisten (≥ 150 m) wurden gefunden; zusätzlich höchstens kurze Stücke (Übergänge).
            #expect(Set(truth.keys ?? []).isSubset(of: Set(found)))
            let extra = (run.matches ?? []).filter { !(truth.keys ?? []).contains($0.key ?? "") }
            #expect(extra.allSatisfy { $0.distance < 250 })
        }
        let counts = DaySummary(segments: result.segments).pisteCounts
        #expect(counts["piste:11"] == 2)
    }
}
