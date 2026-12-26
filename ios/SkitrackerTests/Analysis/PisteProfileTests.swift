import Foundation
import Testing
@testable import Skitracker

/// Höhenprofil der Pisten: aus den mitgelieferten Daten für jede Piste, von oben nach unten.
struct PisteProfileTests {
    private let start = GeoPoint(latitude: 46.98, longitude: 10.32)

    private func way(_ id: String, from a: Double, to b: Double, side: Double = 0, heights: (Double, Double)) -> Piste {
        let base = GeoMath.destination(from: start, bearing: 0, distance: side)
        return Piste(id: id, ref: "99", name: nil, difficulty: .intermediate, isArea: false, isConnection: false,
                     line: [a, b].map { GeoMath.destination(from: base, bearing: 90, distance: $0) }, length: abs(b - a),
                     minElevation: min(heights.0, heights.1), maxElevation: max(heights.0, heights.1), elevations: [heights.0, heights.1])
    }

    @Test func joinsWaysAndRunsDownhill() throws {
        // Zweites Stück bergauf eingezeichnet: Es wird umgedreht und angehängt.
        let all = PisteProfile.all(for: [way("a", from: 0, to: 1000, heights: (2500, 2300)), way("b", from: 1800, to: 1000, heights: (1900, 2300))], terrain: nil)
        let p = try #require(all.first)
        #expect(all.count == 1)
        #expect(abs(p.length - 1800) < 40)
        #expect(abs(p.top - 2500) < 2)
        #expect(abs(p.bottom - 1900) < 12)
        #expect(abs(p.steepest - 50) < 2)          // 400 m auf 800 m
        #expect(p.steepestAt > 1000)
        #expect(p.flat == nil)
        #expect(zip(p.samples, p.samples.dropFirst()).allSatisfy { $0.altitude >= $1.altitude })
    }

    @Test func separateStrandsGetTheirOwnProfile() {
        let all = PisteProfile.all(for: [way("a", from: 0, to: 1000, heights: (2500, 2300)),
                                         way("b", from: 0, to: 600, side: 500, heights: (2200, 2100))], terrain: nil)
        #expect(all.count == 2)
        #expect((all.first?.length ?? 0) > (all.last?.length ?? 0))
    }

    @Test func steepnessFollowsThePisteClasses() {
        #expect(PisteProfile.Steepness(gradient: 25) == .easy)
        #expect(PisteProfile.Steepness(gradient: 33) == .medium)
        #expect(PisteProfile.Steepness(gradient: 41) == .steep)
        #expect(PisteProfile.Steepness(gradient: -3) == .easy)
    }

    private struct Slope: ElevationModel {
        /// 30 % Gefälle nach Osten.
        func elevation(latitude: Double, longitude: Double) -> Double? {
            2500 - 0.3 * GeoMath.distance(GeoPoint(latitude: latitude, longitude: 10.32), GeoPoint(latitude: latitude, longitude: longitude))
        }
    }

    @Test func profileAlongARouteStep() throws {
        let line = [0.0, 300, 500].map { GeoMath.destination(from: start, bearing: 90, distance: $0) }
        let p = try #require(PisteProfile.along(line, terrain: Slope()))
        #expect(abs(p.steepest - 30) < 1)
        #expect(PisteProfile.along([line[0]], terrain: Slope()) == nil)
    }

    @Test func rankingSortsAndFilters() throws {
        let ranking = PisteRanking(resort: try ResortLoader().load("ischgl"), terrain: nil)
        #expect(ranking.entries.count > 60)
        let steepest = ranking.sorted(by: .steepest)
        #expect(zip(steepest, steepest.dropFirst()).allSatisfy { $0.steepest >= $1.steepest })
        let blue = ranking.sorted(by: .longest, level: .blue)
        #expect(!blue.isEmpty && blue.count < ranking.entries.count)
        #expect(blue.allSatisfy { PisteCollection.Level($0.difficulty) == .blue })
        #expect(ranking.sorted(by: .noFlat).allSatisfy { $0.profile.flat == nil })
    }

    /// Länge, Höhen und Gefälle im Kopf kommen von derselben Abfahrt wie das Höhenprofil, nicht aus der Summe aller Varianten.
    @Test func factsMatchTheProfile() throws {
        let resort = try ResortLoader().load("ischgl")
        for (ref, length) in [("13", 1200.0), ("11", 1800), ("12", 2400)] {
            let ways = resort.pistes.filter { $0.groupKey == "piste:\(ref)" }
            let profile = try #require(PisteProfile.all(for: ways, terrain: nil).first)
            let facts = resort.facts(forPisteGroup: "piste:\(ref)", profile: profile)
            #expect(abs(facts.length - length) < 100, "\(ref): \(facts.length)")
            #expect(facts.length == profile.length && facts.drop == profile.top - profile.bottom)
            #expect(abs((facts.gradient ?? 0) - profile.gradient) < 0.001)
        }
    }

    /// Jede Piste im Paket, die nicht nur ein Stummel ist, hat ein Profil mit passenden Höhen.
    @Test func everyPisteOfIschglHasAProfile() throws {
        let resort = try ResortLoader().load("ischgl")
        for (key, ways) in Dictionary(grouping: resort.pistes, by: \.groupKey) {
            // Verbindungen aus einzelnen Stummeln haben keins.
            guard ways.contains(where: { !$0.isArea && $0.length >= 80 }) else { continue }
            let all = PisteProfile.all(for: ways, terrain: nil)
            #expect(!all.isEmpty, "\(key)")
            let top = ways.compactMap(\.maxElevation).max() ?? 0, bottom = ways.compactMap(\.minElevation).min() ?? 0
            for p in all {
                #expect(p.top <= top + 5 && p.bottom >= bottom - 5, "\(key)")
            }
        }
    }
}
