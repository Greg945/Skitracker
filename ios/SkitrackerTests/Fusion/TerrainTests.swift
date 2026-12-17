import Foundation
import Testing
@testable import Skitracker

/// Höhenmodell aus `ischgl.terrain.pmtiles` (FUSION_PLAN Phase 7).
struct TerrainTests {
    @Test func elevationMatchesLiftStations() throws {
        let terrain = try #require(TerrainTiles.bundled(resortID: "ischgl"))
        // Stationshöhen laut OpenSkiMap (lon, lat, Höhe)
        let stations: [(Double, Double, Double)] = [
            (10.3191, 46.982448, 2317.7), (10.336289, 46.988328, 2597.5), (10.301005, 46.99749, 1623.7),
            (10.309416, 46.950697, 2850.4), (10.293728, 47.011564, 1365.8),
        ]
        for (lon, lat, ele) in stations {
            let h = try #require(terrain.elevation(latitude: lat, longitude: lon))
            #expect(abs(h - ele) < 3, "\(h) statt \(ele)")
        }
        // außerhalb der Daten
        #expect(terrain.elevation(latitude: 48.2, longitude: 16.4) == nil)
        // Hang: Talboden flach, Bergflanke steil
        let valley = try #require(terrain.slope(latitude: 47.0118, longitude: 10.2925))
        let flank = try #require(terrain.slope(latitude: 46.9725, longitude: 10.2990))
        #expect(valley.degrees < flank.degrees)
        #expect(flank.degrees > 15 && flank.degrees < 45)
    }

    @Test func tileIDsFollowTheHilbertCurve() {
        #expect(TerrainTiles.tileID(z: 0, x: 0, y: 0) == 0)
        #expect(TerrainTiles.tileID(z: 1, x: 0, y: 0) == 1)
        #expect(TerrainTiles.tileID(z: 1, x: 0, y: 1) == 2)
        #expect(TerrainTiles.tileID(z: 1, x: 1, y: 1) == 3)
        #expect(TerrainTiles.tileID(z: 1, x: 1, y: 0) == 4)
        #expect(TerrainTiles.tileID(z: 2, x: 0, y: 0) == 5)
    }

    @Test func turnsGetTerrainSlope() async throws {
        let demo = try await FusionTests.loadDemo()
        let input = try #require(demo.input())
        let run = try #require(FusionEngine.fuse(input))
        let terrain = try #require(TerrainTiles.bundled(resortID: "ischgl"))
        let report = TurnSegmentation.analyze(run, terrain: terrain)
        #expect(report.turns.allSatisfy { $0.terrainSlope != nil })
        #expect((report.averageTerrainSlope ?? 0) > 0)
    }
}
