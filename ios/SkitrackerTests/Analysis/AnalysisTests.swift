import Foundation
import Testing
@testable import Skitracker

/// Heatmap, Höhenprofil, Rekorde und Pisten-Sammlung (Phase 4).
@MainActor
struct AnalysisTests {
    /// Gerade Linie nach Süden, 10 m je Punkt, mit vorgegebenen Geschwindigkeiten.
    private func line(_ speeds: [Double], altitudeStep: Double = -2) -> [TrackPoint] {
        speeds.enumerated().map { i, v in
            TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: Double(i)),
                       coordinate: GeoPoint(latitude: 47 - Double(i) * 10 / 111_195, longitude: 10.3),
                       altitude: 2500 + Double(i) * altitudeStep, speed: v, horizontalAccuracy: 5)
        }
    }

    private func realDay() async throws -> (points: [TrackPoint], segments: [Segment], resort: Resort) {
        let resort = try ResortLoader().load("ischgl")
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var engine = TrackingEngine()
        for entry in log.entries { engine.process(entry.event) }
        let points = engine.drainPoints()
        return (points, DayAnalyzer(resortFor: { _ in resort }).analyze(points).segments, resort)
    }

    // MARK: Farbskala und Heatmap

    @Test func speedScaleEndsAndClamps() {
        let slow = SpeedScale.rgb(forSpeed: 0), fast = SpeedScale.rgb(forSpeed: 200 / 3.6)
        #expect(slow == SpeedScale.rgb(hex: SpeedScale.stops.first!.hex))
        #expect(fast == SpeedScale.rgb(hex: SpeedScale.stops.last!.hex))
        #expect(SpeedScale.rgb(forSpeed: -3) == slow)
    }

    @Test func heatmapPiecesCoverTheRunWithoutGaps() {
        let speeds = (0..<200).map { 3 + 15 * sin(Double($0) / 20) + 10 }
        let points = line(speeds)
        let pieces = SpeedHeatmap.pieces(points, range: 10...180)
        #expect(pieces.first?.range.lowerBound == 10)
        #expect(pieces.last?.range.upperBound == 180)
        #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.range.upperBound == $1.range.lowerBound })
        #expect(pieces.allSatisfy { $0.range.count >= 2 && $0.range.count <= 21 })
        // Farbe eines Stücks liegt nahe an den Punkten darin (3-km/h-Stufen).
        for p in pieces {
            let inner = points[p.range.lowerBound..<p.range.upperBound].map(\.speed)
            #expect(inner.allSatisfy { abs($0 - p.speed) < 3 / 3.6 })
        }
    }

    @Test func fastestPointIgnoresSingleSpike() {
        var speeds = Array(repeating: 10.0, count: 50)
        speeds[10] = 30            // einzelner Ausreißer
        speeds[30...32] = [18, 19, 18]
        let i = SpeedHeatmap.fastestIndex(line(speeds), range: 0...49)
        #expect(i == 31)
    }

    @Test func profileIsThinnedButKeepsEnds() {
        let points = line(Array(repeating: 12, count: 1000))
        let samples = ElevationProfile.samples(points, range: 0...999, maxSamples: 100)
        #expect(samples.count <= 101)
        #expect(samples.first?.index == 0)
        #expect(samples.last?.index == 999)
        #expect(abs(samples.last!.distance - 9990) < 20)
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0.distance < $1.distance })
        #expect(ElevationProfile.nearest(samples, toDistance: 5000).map { abs($0.distance - 5000) < 120 } == true)
    }

    // MARK: Rekorde und Sammlung

    @Test func recordsOfTheRealDay() async throws {
        let (points, segments, _) = try await realDay()
        let day = RecordBook.DayInput(id: UUID(), date: .now, segments: segments,
                                      maxAltitude: points.map(\.altitude).max())
        let book = RecordBook(days: [day])
        let runs = segments.filter { $0.kind == .run }
        #expect(book.entry(.topSpeed)?.value == runs.map(\.maxSpeed).max())
        #expect(book.entry(.mostRunsDay)?.value == 5)
        #expect(book.entry(.longestRun)?.segment == runs.max { $0.distance < $1.distance })
        #expect(book.pistes["piste:11"]?.count == 2)
        #expect(book.lifts["lift:B3"] == 2)
        // Zeit und Tempo je Pistenstück sind gesetzt und plausibel.
        let matches = runs.flatMap { $0.matches ?? [] }
        #expect(matches.allSatisfy { ($0.duration ?? -1) >= 0 && ($0.maxSpeed ?? 0) <= 30 })
        #expect(book.pistes.values.contains { ($0.bestAverage ?? 0) > 5 })

        // Zwei gleiche Tage: Zählungen verdoppeln sich, Rekorde bleiben beim ersten Tag.
        var second = day
        second.id = UUID()
        let both = RecordBook(days: [day, second])
        #expect(both.pistes["piste:11"]?.count == 4)
        #expect(both.entry(.topSpeed)?.dayID == day.id)
    }

    @Test func collectionAndBadges() async throws {
        let (_, segments, resort) = try await realDay()
        let book = RecordBook(days: [.init(id: UUID(), date: .now, segments: segments, maxAltitude: nil)])
        let c = PisteCollection(resort: resort, records: book)
        #expect(c.items.count > 60)
        #expect(Set(c.items.map(\.key)).count == c.items.count)
        #expect(c.items.allSatisfy { !$0.ref.isEmpty })
        #expect(c.drivenCount >= 5 && c.drivenCount < c.items.count)
        #expect(c.items.first?.ref == "1")   // natürliche Sortierung: 1, 1a, 2 …
        func badge(_ id: String) -> PisteCollection.Badge? { c.badges.first { $0.id == id } }
        #expect(badge("first")?.achieved == true)
        #expect(badge("summit")?.achieved == false)
        #expect(badge("region-samnaun")?.achieved == false)
        #expect(badge("all-black")?.progress.map { $0 < 1 } == true)

        // Greitspitzbahn (O1, höchster Lift, in Samnaun) holt zwei Abzeichen.
        let lift = Segment(kind: .lift, start: .now, end: .now, startIndex: 0, endIndex: 1,
                           matches: [ElementMatch(key: "lift:O1", startIndex: 0, endIndex: 1, distance: 1000)])
        let book2 = RecordBook(days: [.init(id: UUID(), date: .now, segments: [lift], maxAltitude: nil)])
        let c2 = PisteCollection(resort: resort, records: book2)
        #expect(c2.badges.first { $0.id == "summit" }?.achieved == true)
        #expect(c2.badges.first { $0.id == "region-samnaun" }?.achieved == true)
    }
}
