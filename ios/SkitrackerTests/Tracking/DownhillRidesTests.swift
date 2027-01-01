import Foundation
import Testing
@testable import Skitracker

/// Talfahrt mit der Bahn, Autofahrten und Tempo-Sprünge: was wie eine Abfahrt aussieht, aber keine ist.
@MainActor
struct DownhillRidesTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func resort() throws -> Resort { try ResortLoader().load("ischgl") }

    /// 1 Punkt pro Sekunde entlang einer Linie, `offset` m seitlich versetzt.
    private func ride(along line: [GeoPoint], from high: Double, to low: Double, speed: Double, start: Date,
                      offset: (Double) -> Double = { _ in 0 }) -> [TrackPoint] {
        let projection = LocalProjection(origin: line[0])
        let xy = line.map { projection.project($0) }
        var along = [0.0]
        for (a, b) in zip(xy, xy.dropFirst()) { along.append(along.last! + hypot(b.east - a.east, b.north - a.north)) }
        let length = along.last!
        return stride(from: 0.0, through: length, by: speed).enumerated().map { i, s in
            let k = max(1, along.firstIndex { $0 >= s } ?? along.count - 1)
            let f = (s - along[k - 1]) / max(along[k] - along[k - 1], 1e-9)
            let dx = xy[k].east - xy[k - 1].east, dy = xy[k].north - xy[k - 1].north
            let n = max(hypot(dx, dy), 1e-9), o = offset(s)
            let p = projection.unproject(east: xy[k - 1].east + f * dx - dy / n * o, north: xy[k - 1].north + f * dy + dx / n * o)
            return TrackPoint(timestamp: start + Double(i), coordinate: p, altitude: high + (low - high) * s / length,
                              speed: speed, horizontalAccuracy: 8)
        }
    }

    private func stand(at p: TrackPoint, seconds: Int) -> [TrackPoint] {
        (1...seconds).map { TrackPoint(timestamp: p.timestamp + Double($0), coordinate: p.coordinate, altitude: p.altitude, speed: 0.1, horizontalAccuracy: 8) }
    }

    @Test func gondolaDownIsALiftRideWithTheRightLift() throws {
        let r = try resort()
        let lift = try #require(r.lifts.first { $0.name == "Pardatschgratbahn" })
        let points = ride(along: lift.line.reversed(), from: 2613, to: 1352, speed: 6, start: t0) { 10 * sin($0 / 40) }
        let result = DayAnalyzer(resortFor: { _ in r }).analyze(points)
        #expect(result.segments.map(\.kind) == [.lift])
        let s = try #require(result.segments.first)
        #expect(s.isDownhillRide)
        #expect(s.primaryKey == lift.groupKey)
        #expect(abs(s.rideElevation - 1261) < 60)
        #expect(DaySummary(segments: result.segments).runs.isEmpty)
    }

    /// Restzeit im Lift aus dem eigenen Fortschritt: halbe Strecke, 5 m/s.
    @Test func liftProgressTellsTheTimeToTheTop() throws {
        let r = try resort()
        let lift = try #require(r.lifts.first { $0.name == "Velillbahn" })
        let line = try #require(LiftLine(lift))
        let up = ride(along: lift.line, from: 2318, to: 2598, speed: 5, start: t0) { 6 * sin($0 / 40) }
        let progress = LiftProgress(lifts: r.lifts)
        let half = up.prefix(up.count / 2)
        let status = try #require(progress.status(half))
        #expect(status.key == lift.groupKey)
        #expect(abs(status.fraction - 0.5) < 0.03)
        #expect(abs(status.remaining - line.length / 2 / 5) < 15)
        #expect(!status.endsAtMiddleStation)
        #expect(progress.status(up.prefix(10)) == nil)   // gerade erst eingestiegen
        // Anstehen vorher macht die Fahrt nicht langsamer
        let queue = (0..<60).map { TrackPoint(timestamp: t0 - Double(60 - $0), coordinate: up[0].coordinate, altitude: 2318, speed: 0.1, horizontalAccuracy: 8) }
        let early = try #require(progress.status(queue + up.prefix(40)))
        #expect(abs(early.remaining - (line.length - 195) / 5) < 25)
        #expect(progress.status(half + stand(at: half.last!, seconds: 120)) == nil)   // Lift steht
        #expect(progress.status(ride(along: lift.line.reversed(), from: 2598, to: 2318, speed: 5, start: t0)) == nil)
    }

    /// Eine Schlange, die alle 60 s 15 m vorrückt, ist ein einziges Anstehen; die Mittagspause neben der Station gehört nicht dazu.
    @Test func movingQueueCountsAsOneWait() throws {
        let lift = try #require(try resort().lifts.filter { $0.kind == .chairLift }.max { $0.length < $1.length })
        let base = lift.line[0], back = GeoMath.bearing(from: lift.line[0], to: lift.line[1]) + 180
        func at(_ meters: Double) -> GeoPoint { GeoMath.destination(from: base, bearing: back, distance: meters) }
        func after(_ p: [TrackPoint], _ first: GeoPoint) -> TrackPoint {
            var last = p.last!
            last.coordinate = first
            return last
        }
        let arrival = ride(along: [at(1500), at(75)], from: 2300, to: 2000, speed: 12, start: t0)
        var queue = arrival
        for step in 0..<5 {
            queue += stand(at: after(queue, at(75 - Double(step) * 15)), seconds: 60)
            queue += ride(along: [at(75 - Double(step) * 15), at(60 - Double(step) * 15)], from: 2000, to: 2000, speed: 1.2, start: queue.last!.timestamp + 1)
        }
        queue += stand(at: after(queue, base), seconds: 60)
        let wait = queue.last!.timestamp.timeIntervalSince(arrival.last!.timestamp)
        queue += ride(along: lift.line, from: 2000, to: 2500, speed: 5, start: queue.last!.timestamp + 1)
        let segments = SegmentDetector.detect(queue)
        #expect(segments.map(\.kind) == [.run, .queue, .lift])
        #expect(abs((segments.first { $0.kind == .queue }?.duration ?? 0) - wait) < 20)

        var lunch = arrival + stand(at: after(arrival, at(40)), seconds: 900)
        lunch += ride(along: [at(40), base], from: 2000, to: 2000, speed: 1.3, start: lunch.last!.timestamp + 1)
        lunch += stand(at: after(lunch, base), seconds: 60)
        lunch += ride(along: lift.line, from: 2000, to: 2500, speed: 5, start: lunch.last!.timestamp + 1)
        #expect((SegmentDetector.detect(lunch).first { $0.kind == .queue }?.duration ?? 0) < 90)
    }

    /// Schon kurz nach dem Einsteigen, wenn die Erkennung die Fahrt noch für Gehen hält; wer wirklich geht, sitzt in keinem Lift.
    @Test func liftIsKnownSoonAfterBoarding() throws {
        let r = try resort()
        let lift = try #require(r.lifts.filter { $0.kind == .chairLift }.max { $0.length < $1.length })
        let progress = LiftProgress(lifts: r.lifts)
        let riding = Array(ride(along: lift.line, from: 2000, to: 2500, speed: 5, start: t0).prefix(35))
        let segments = SegmentDetector.detect(riding)
        #expect(segments.last?.kind == .walk)
        #expect(progress.status(riding, segments: segments)?.key == lift.groupKey)
        let walking = Array(ride(along: lift.line, from: 2000, to: 2500, speed: 1.2, start: t0).prefix(80))
        #expect(progress.status(walking, segments: SegmentDetector.detect(walking)) == nil)
    }

    /// Ab der Mittelstation laufen A1 und A3 nebeneinander. Auch wenn der Ort näher an A3 liegt: Unten eingestiegen ist man in A1.
    @Test func parallelLiftIsDecidedByTheWholeRide() throws {
        let r = try resort()
        let own = r.lifts.filter { $0.groupKey == "lift:A1" }.sorted { ($0.bottomElevation ?? 0) < ($1.bottomElevation ?? 0) }
        let lower = try #require(own.first), upper = try #require(own.last)
        let middle = try #require(upper.line.first)
        let other = try #require(r.lifts.filter { $0.groupKey == "lift:A3" }.min {
            GeoMath.distance($0.line[0], middle) < GeoMath.distance($1.line[0], middle)
        })
        var points = ride(along: lower.line, from: 1377, to: 1900, speed: 6, start: t0)
        points += ride(along: other.line, from: 1900, to: 2300, speed: 6, start: points.last!.timestamp + 1).prefix(150)
        let progress = LiftProgress(lifts: r.lifts)
        #expect(progress.status(points.suffix(120))?.key == "lift:A3")
        #expect(progress.status(points.suffix(120), ride: points[...])?.key == "lift:A1")
    }

    /// Zwei Strecken bergauf mit 120 m dazwischen, weit weg von jedem Lift der Karte.
    private func twoClimbs(turn: Double, speed: Double, change: Double) -> [TrackPoint] {
        let a = GeoPoint(latitude: 47.5, longitude: 11.5)
        let b = GeoMath.destination(from: a, bearing: 40, distance: 800)
        let c = GeoMath.destination(from: b, bearing: 40, distance: 120)
        let d = GeoMath.destination(from: c, bearing: 40 + turn, distance: 800)
        var points = ride(along: [a, b], from: 1500, to: 1700, speed: 5, start: t0)
        points += ride(along: [b, c], from: 1700, to: 1700 + change, speed: speed, start: points.last!.timestamp + 1)
        points += ride(along: [c, d], from: 1700 + change, to: 1900 + change, speed: 5, start: points.last!.timestamp + 1)
        return points
    }

    /// Kennt die Karte den Lift nicht, zählt: geradeaus und gleich schnell weiter ist eine Fahrt, sonst sind es zwei.
    @Test func unknownLiftWithWrongAltitudeIsOneRide() {
        func lifts(_ points: [TrackPoint]) -> Int { DayAnalyzer().analyze(points).segments.count { $0.kind == .lift } }
        let disturbed = twoClimbs(turn: 0, speed: 5, change: -12)
        #expect(SegmentDetector.detect(disturbed).count { $0.kind == .lift } == 2)
        #expect(lifts(disturbed) == 1)
        #expect(lifts(twoClimbs(turn: 0, speed: 1.3, change: 0)) == 2)   // zu Fuß zum nächsten Lift
        #expect(lifts(twoClimbs(turn: 0, speed: 10, change: -12)) == 2)  // auf Ski hinüber
        #expect(lifts(twoClimbs(turn: 70, speed: 5, change: -12)) == 2)  // in eine andere Richtung
    }

    /// Fährt die Trasse bergauf und bleibt an den genannten Stellen (Anteil der Strecke) stehen.
    private func rideUp(_ lift: Lift, stopsAt stops: [Double], seconds: Int) -> [TrackPoint] {
        let up = ride(along: lift.line, from: 2000, to: 2500, speed: 5, start: t0)
        var points: [TrackPoint] = [], delay = 0.0
        for (i, p) in up.enumerated() {
            var p = p
            p.timestamp += delay
            points.append(p)
            if stops.contains(where: { Int($0 * Double(up.count)) == i }) {
                points += stand(at: p, seconds: seconds)
                delay += Double(seconds)
            }
        }
        return points
    }

    @Test func liftStandingStillOnTheWayIsOneRide() throws {
        let r = try resort()
        let lift = try #require(r.lifts.filter { $0.kind == .chairLift }.max { $0.length < $1.length })
        let points = rideUp(lift, stopsAt: [0.3, 0.7], seconds: 150)
        #expect(SegmentDetector.detect(points).count { $0.kind == .lift } == 3)
        let result = DayAnalyzer(resortFor: { _ in r }).analyze(points)
        #expect(result.segments.map(\.kind) == [.lift])
        #expect(result.segments.first?.primaryKey == lift.groupKey)
        #expect(WaitTimes(days: [.init(id: UUID(), date: t0, segments: result.segments)]).total == 0)
    }

    /// Schlechter Empfang: Die Höhe bleibt mitten im Lift stehen oder fällt sogar. Der Ort zeigt, dass es eine Fahrt ist.
    @Test(arguments: [0.0, -80.0]) func liftWithWrongAltitudeOnTheWayIsOneRide(change: Double) throws {
        let r = try resort()
        let lift = try #require(r.lifts.filter { $0.kind == .chairLift }.max { $0.length < $1.length })
        var points = ride(along: lift.line, from: 2000, to: 2500, speed: 5, start: t0)
        for i in points.indices {
            let f = Double(i) / Double(points.count - 1)
            points[i].altitude = f < 0.4 ? 2000 + 500 * f : f < 0.6 ? 2200 + change * (f - 0.4) / 0.2 : 2200 + change + 500 * (f - 0.6)
        }
        #expect(SegmentDetector.detect(points).count > 1)
        #expect(DayAnalyzer(resortFor: { _ in r }).analyze(points).segments.map(\.kind) == [.lift])
    }

    /// Steigt der Lift zu flach oder reißt das Tempo aus, sieht die Fahrt aus wie Gehen oder Autofahren. Die Trasse entscheidet.
    @Test(arguments: [false, true]) func rideAlongALiftLineIsALift(speedOutlier: Bool) throws {
        let r = try resort()
        let lift = try #require(r.lifts.filter { $0.kind == .chairLift }.max { $0.length < $1.length })
        let seconds = lift.length / 5
        var points = ride(along: lift.line, from: 2000, to: 2000 + seconds * (speedOutlier ? 1 : 0.25), speed: 5, start: t0)
        if speedOutlier { for i in 100..<104 { points[i].speed = 17 } }
        #expect(SegmentDetector.detect(points).map(\.kind) == [speedOutlier ? .other : .walk])
        #expect(DayAnalyzer(resortFor: { _ in r }).analyze(points).segments.map(\.kind) == [.lift])
    }

    /// An der Station umsteigen und wieder anstehen bleibt getrennt.
    @Test func changingLiftsAtAStationStaysTwoRides() throws {
        let r = try resort()
        let lift = try #require(r.lifts.filter { $0.kind == .chairLift }.max { $0.length < $1.length })
        var points = rideUp(lift, stopsAt: [], seconds: 0)
        points += stand(at: points.last!, seconds: 200)
        let top = points.last!
        let next = GeoMath.destination(from: top.coordinate, bearing: 0, distance: 1500)
        points += ride(along: [top.coordinate, next], from: top.altitude, to: top.altitude + 400, speed: 5, start: top.timestamp + 1)
        let kinds = LiftStops(lifts: r.lifts).apply(to: SegmentDetector.detect(points), points: points, tuning: .standard).map(\.kind)
        #expect(kinds == [.lift, .queue, .lift])
    }

    /// Kurzes Warten an der Bergstation verschmilzt sonst Abfahrt und Talfahrt.
    @Test func skiingToTheStationStaysARun() throws {
        let r = try resort()
        let lift = try #require(r.lifts.first { $0.name == "Pardatschgratbahn" })
        let top = try #require(lift.line.last)
        // 900 m Abfahrt von oben zur Bergstation, quer zur Trasse
        let first = GeoMath.destination(from: top, bearing: GeoMath.bearing(from: lift.line[0], to: top) + 60, distance: 900)
        var points = ride(along: [first, top], from: 2800, to: 2613, speed: 12, start: t0)
        points += stand(at: points.last!, seconds: 60)
        points += ride(along: lift.line.reversed(), from: 2613, to: 1352, speed: 6, start: points.last!.timestamp + 1)
        let segments = DayAnalyzer(resortFor: { _ in r }).analyze(points).segments
        #expect(segments.count { $0.kind == .run } == 1)
        #expect(segments.count { $0.kind == .lift } == 1)
        #expect(zip(segments, segments.dropFirst()).allSatisfy { $0.endIndex + 1 == $1.startIndex })
        #expect(abs((segments.first { $0.kind == .run }?.descent ?? 0) - 187) < 25)
    }

    /// Wer in Schwüngen neben der Trasse hinunterfährt, bleibt eine Abfahrt.
    @Test func skiingNearTheLiftLineIsStillARun() throws {
        let r = try resort()
        let lift = try #require(r.lifts.first { $0.name == "Pardatschgratbahn" })
        let points = ride(along: lift.line.reversed(), from: 2613, to: 1352, speed: 12, start: t0) { 150 * sin($0 / 200) }
        #expect(DayAnalyzer(resortFor: { _ in r }).analyze(points).segments.map(\.kind) == [.run])
    }

    @Test func realDayHasNoDownhillRides() async throws {
        let r = try resort()
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var engine = TrackingEngine()
        for e in log.entries { engine.process(e.event) }
        let segments = DayAnalyzer(resortFor: { _ in r }).analyze(engine.drainPoints()).segments
        #expect(segments.count { $0.isDownhillRide } == 0)
    }

    @Test func drivingUpTheValleyIsNoLift() {
        var b = SegmentDetectorTests.Builder()
        b.add(600, speed: 20, climb: 0.5); b.stand(200); b.lift(); b.run(); b.stand(60)
        let kinds = SegmentDetector.detect(b.points).map(\.kind)
        #expect(kinds.count { $0 == .lift } == 1)
        #expect(kinds.first == .other)
    }

    // MARK: Tempo

    /// `step`: Weg je Sekunde, nil = passend zum Tempo.
    private func engine(speeds: [Double], accuracy: Double = 0.5, step: Double? = 15) -> TrackingEngine {
        var engine = TrackingEngine()
        var way = 0.0
        for (i, v) in speeds.enumerated() {
            if i > 0 { way += step ?? (speeds[i - 1] + v) / 2 }
            let p = GeoPoint(latitude: 46.98 + way / 111_195, longitude: 10.31)
            engine.process(.location(LocationReading(timestamp: t0 + Double(i), coordinate: p, altitude: 2000, horizontalAccuracy: 5,
                                                     verticalAccuracy: 5, speed: v, speedAccuracy: accuracy)))
        }
        return engine
    }

    /// Ein falscher Wert über zwei Messungen ändert weder Höchsttempo noch Tacho.
    @Test func impossibleSpeedJumpIsIgnored() {
        var speeds = [Double](repeating: 15, count: 40)
        speeds[20] = 38; speeds[21] = 39
        let m = engine(speeds: speeds).metrics
        #expect(m.maxSpeed < 16)
        #expect(m.currentSpeed < 16)
    }

    @Test func fastSkiersKeepTheirTopSpeed() {
        // 0 → 30 m/s mit 4 m/s², dann 5 s halten
        let speeds = (0...7).map { Double($0) * 4 } + [Double](repeating: 30, count: 5)
        #expect(engine(speeds: speeds, step: nil).metrics.maxSpeed > 29.9)
    }

    @Test func gateFollowsALastingChange() {
        var gate = SpeedGate()
        let tuning = TrackingTuning.standard
        func accepts(_ t: Double, _ v: Double) -> Bool { gate.accepts(.init(time: t0 + t, speed: v, accuracy: 0.4), tuning: tuning) }
        #expect(accepts(0, 2))
        #expect(!accepts(1, 40))
        #expect(!accepts(2, 40))
        #expect(accepts(3, 40))
        #expect(gate.rejectedCount == 2)
    }

    /// Ohne GPS-Signal bleibt der Tacho nicht stehen.
    @Test func speedFadesWithoutNewFixes() {
        var e = engine(speeds: [Double](repeating: 15, count: 20))
        for s in 20...60 {
            e.process(.altitude(AltitudeReading(timestamp: t0 + Double(s), relativeAltitude: 0, pressure: nil)))
        }
        #expect(e.metrics.currentSpeed == 0)
        #expect(e.metrics.maxSpeed > 14.9)
    }
}
