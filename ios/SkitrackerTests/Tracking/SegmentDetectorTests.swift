import Foundation
import Testing
@testable import Skitracker

/// Einzelfälle der Abschnitts-Erkennung mit künstlichen Punkten (1 Punkt pro Sekunde).
struct SegmentDetectorTests {
    /// Baut einen Tag aus Bausteinen: Dauer, Tempo, Höhenänderung pro Sekunde.
    struct Builder {
        var points: [TrackPoint] = []
        var t = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var north = 0.0
        var altitude = 1400.0
        let projection = LocalProjection(origin: GeoPoint(latitude: 47.0, longitude: 10.3))

        mutating func add(_ seconds: Int, speed: Double, climb: Double) {
            for _ in 0..<seconds {
                points.append(TrackPoint(timestamp: t, coordinate: projection.unproject(east: 0, north: north),
                                         altitude: altitude, speed: speed, horizontalAccuracy: 5))
                t += 1; north += speed; altitude += climb
            }
        }
        mutating func stand(_ s: Int) { add(s, speed: 0.1, climb: 0) }
        mutating func lift(_ s: Int = 300) { add(s, speed: 5, climb: 1.5) }
        mutating func run(_ s: Int = 150) { add(s, speed: 15, climb: -3) }
        mutating func walk(_ s: Int, climb: Double = 0) { add(s, speed: 1.3, climb: climb) }
    }

    private func kinds(_ b: Builder) -> [SegmentKind] {
        SegmentDetector.detect(b.points).map(\.kind)
    }

    @Test func classicLoop() {
        var b = Builder()
        b.walk(60); b.stand(120); b.lift(); b.run(); b.stand(180); b.lift(); b.run(); b.stand(60)
        #expect(kinds(b) == [.walk, .queue, .lift, .run, .queue, .lift, .run, .pause])
    }

    @Test func shortStopInsideRunDoesNotSplitIt() {
        var b = Builder()
        b.lift(); b.run(80); b.stand(90); b.run(80); b.stand(60)
        #expect(kinds(b) == [.lift, .run, .pause])
    }

    @Test func longStopSplitsTheRun() {
        var b = Builder()
        b.lift(); b.run(80); b.stand(300); b.run(80); b.stand(60)
        #expect(kinds(b) == [.lift, .run, .pause, .run, .pause])
    }

    @Test func shortCounterClimbIsNotALift() {
        var b = Builder()
        b.lift(); b.run(80)
        b.add(40, speed: 4, climb: 0.6)   // Gegenhang: 24 m in 40 s
        b.run(80); b.stand(60)
        #expect(kinds(b) == [.lift, .run, .pause])
    }

    @Test func slowSlideWhileWalkingIsNotARun() {
        var b = Builder()
        b.walk(60); b.add(30, speed: 2.5, climb: -0.6); b.walk(60); b.stand(60)
        #expect(!kinds(b).contains(.run))
    }

    @Test func longLunchBeforeLiftIsPauseNotQueue() {
        var b = Builder()
        b.lift(); b.run(); b.stand(40 * 60); b.lift(); b.run(); b.stand(30)
        #expect(kinds(b) == [.lift, .run, .pause, .lift, .run, .pause])
    }

    @Test func statisticsOfARun() throws {
        var b = Builder()
        b.lift(); b.run(100); b.stand(60)
        let run = try #require(SegmentDetector.detect(b.points).first { $0.kind == .run })
        #expect(abs(run.descent - 300) < 25)
        #expect(abs(run.distance - 1500) < 150)
        #expect(abs(run.maxSpeed - 15) < 0.01)
        #expect(abs(run.duration - 100) < 15)
    }

    @Test func tooFewPointsGiveNoSegments() {
        #expect(SegmentDetector.detect([]).isEmpty)
        var b = Builder(); b.stand(1)
        #expect(SegmentDetector.detect(b.points).isEmpty)
    }
}
