import Foundation
import Testing
@testable import Skitracker

/// Statistik je Piste bzw. Lift für das Detailblatt auf der Karte.
struct ElementStatsTests {
    private let t0 = Date(timeIntervalSince1970: 1_768_464_000)   // 15.1.2026

    private func run(at minute: Double, duration: Double = 300, distance: Double = 2000, maxSpeed: Double = 20,
                     parts: [ElementMatch]) -> Segment {
        Segment(kind: .run, start: t0 + minute * 60, end: t0 + minute * 60 + duration, startIndex: 0, endIndex: 1,
                distance: distance, maxSpeed: maxSpeed, matches: parts)
    }

    private func lift(at minute: Double, key: String, duration: Double = 420, ascent: Double = 500) -> Segment {
        Segment(kind: .lift, start: t0 + minute * 60, end: t0 + minute * 60 + duration, startIndex: 0, endIndex: 1,
                distance: 1500, ascent: ascent, matches: [ElementMatch(key: key, startIndex: 0, endIndex: 1, distance: 1500)])
    }

    private func queue(at minute: Double, duration: Double) -> Segment {
        Segment(kind: .queue, start: t0 + minute * 60, end: t0 + minute * 60 + duration, startIndex: 0, endIndex: 1)
    }

    @Test func pisteRidesUseOnlyTheMatchingParts() {
        let r1 = run(at: 0, parts: [
            ElementMatch(key: "piste:12", startIndex: 0, endIndex: 1, distance: 1200, duration: 100, maxSpeed: 22),
            ElementMatch(key: "piste:3", startIndex: 1, endIndex: 2, distance: 800, duration: 200, maxSpeed: 15),
        ])
        let r2 = run(at: 60, parts: [
            ElementMatch(key: "piste:12", startIndex: 0, endIndex: 1, distance: 1000, duration: 125, maxSpeed: 18),
        ])
        let other = run(at: 120, parts: [ElementMatch(key: "piste:3", startIndex: 0, endIndex: 1, distance: 900)])
        let day = RecordBook.DayInput(id: UUID(), date: t0, segments: [r1, r2, other], maxAltitude: nil)

        let stats = ElementStats(key: "piste:12", days: [day])
        #expect(stats.count == 2)
        #expect(stats.dayCount == 1)
        #expect(stats.rides.first?.start == r2.start)            // neueste zuerst
        #expect(stats.topSpeed?.maxSpeed == 22)
        #expect(stats.totalDistance == 2200)
        #expect(stats.fastestAverage?.averageSpeed == 12)        // 1200 m in 100 s
        #expect(!stats.isLift)
    }

    @Test func missingPartDurationIsEstimatedFromDistance() {
        let r = run(at: 0, duration: 400, distance: 2000, maxSpeed: 19,
                    parts: [ElementMatch(key: "piste:7", startIndex: 0, endIndex: 1, distance: 500)])
        let stats = ElementStats(key: "piste:7", days: [.init(id: UUID(), date: t0, segments: [r], maxAltitude: nil)])
        #expect(stats.rides.first?.duration == 100)              // ein Viertel der Strecke
        #expect(stats.rides.first?.maxSpeed == 19)               // Abfahrt als Rückfall
    }

    @Test func shortTouchDoesNotBecomeTheBestAverage() {
        let long = run(at: 0, parts: [ElementMatch(key: "piste:1", startIndex: 0, endIndex: 1, distance: 1500,
                                                   duration: 150, maxSpeed: 15)])
        let touch = run(at: 30, parts: [ElementMatch(key: "piste:1", startIndex: 0, endIndex: 1, distance: 60,
                                                     duration: 2, maxSpeed: 30)])
        let long2 = run(at: 60, parts: [ElementMatch(key: "piste:1", startIndex: 0, endIndex: 1, distance: 1400,
                                                     duration: 200, maxSpeed: 14)])
        let stats = ElementStats(key: "piste:1", days: [.init(id: UUID(), date: t0, segments: [long, touch, long2],
                                                              maxAltitude: nil)])
        #expect(stats.fastestAverage?.start == long.start)
        #expect(stats.fastestTime?.start == long.start)
        #expect(stats.averageTime == 175)                        // Mittel aus 150 s und 200 s
    }

    /// Piste 63 zeigte „Bestzeit 0:11 min“, gefahren waren davon nur 122 m. Zählen dürfen nur Fahrten über fast die ganze Piste.
    @Test func onlyNearlyCompleteRidesGetABestTime() throws {
        let ways = try ResortLoader().load("ischgl").pistes.filter { $0.groupKey == "piste:63" }
        let full = try #require(PisteProfile.fullLength(of: ways))
        #expect(abs(full - 2700) < 100)
        func ride(at minute: Double, _ distance: Double, _ duration: Double) -> Segment {
            run(at: minute, parts: [ElementMatch(key: "piste:63", startIndex: 0, endIndex: 1, distance: distance, duration: duration, maxSpeed: 15)])
        }
        func stats(_ rides: [Segment]) -> ElementStats {
            ElementStats(key: "piste:63", days: [.init(id: UUID(), date: t0, segments: rides, maxAltitude: nil)], fullLength: full)
        }
        let touch = stats([ride(at: 0, 122, 11)])
        #expect(touch.count == 1 && touch.totalDistance == 122)
        #expect(touch.fastestTime == nil && touch.averageTime == nil && touch.fastestAverage == nil)
        #expect(touch.topSpeed != nil)

        let all = stats([ride(at: 0, 122, 11), ride(at: 20, 300, 30), ride(at: 40, 2650, 300), ride(at: 60, 2300, 280), ride(at: 80, 1900, 100)])
        #expect(all.fastestTime?.duration == 280)
        #expect(all.averageTime == 290)
    }

    /// Verbundene Wege zählen zusammen, Varianten nebeneinander nicht.
    @Test func fullLengthFollowsConnectedWays() throws {
        let pistes = try ResortLoader().load("ischgl").pistes
        func full(_ ref: String) -> Double { PisteProfile.fullLength(of: pistes.filter { $0.groupKey == "piste:" + ref }) ?? 0 }
        #expect(full("22") > 2300)
        #expect(full("1") < 6000)
        #expect(PisteProfile.fullLength(of: []) == nil)
    }

    @Test func liftRidesCountWaitsAndAscent() {
        let day1 = RecordBook.DayInput(id: UUID(), date: t0, segments: [
            queue(at: 0, duration: 240), lift(at: 4, key: "lift:A1"),
            lift(at: 30, key: "lift:A1"),
            lift(at: 60, key: "lift:B3"),
        ], maxAltitude: nil)
        let day2 = RecordBook.DayInput(id: UUID(), date: t0 + 86_400, segments: [
            queue(at: 1440, duration: 600), lift(at: 1450, key: "lift:A1", duration: 480),
        ], maxAltitude: nil)

        let stats = ElementStats(key: "lift:A1", days: [day1, day2])
        #expect(stats.isLift)
        #expect(stats.count == 3)
        #expect(stats.dayCount == 2)
        #expect(stats.waits == [600, 0, 240])
        #expect(stats.averageWait == (600 + 240) / 3.0)
        #expect(stats.longestWait == 600)
        #expect(stats.averageRideTime == (420 + 420 + 480) / 3.0)
        #expect(stats.totalAscent == 1500)
    }

    @Test func neverRiddenIsEmpty() {
        let stats = ElementStats(key: "piste:99", days: [])
        #expect(stats.rides.isEmpty)
        #expect(stats.topSpeed == nil)
        #expect(stats.averageWait == nil)
    }

    @Test func factsDescribeTheLongestDescent() {
        func way(_ id: String, ref: String, length: Double, top: Double, bottom: Double, area: Bool = false) -> Piste {
            Piste(id: id, ref: ref, name: nil, difficulty: .intermediate, isArea: area, isConnection: false,
                  line: [], length: length, minElevation: bottom, maxElevation: top)
        }
        func section(_ id: String, length: Double, bottom: Double, top: Double, duration: Double?, capacity: Double) -> Lift {
            Lift(id: id, ref: "A1", name: nil, kind: .gondola, line: [], length: length, bottomElevation: bottom,
                 topElevation: top, duration: duration, capacity: capacity, heated: nil, bubble: nil)
        }
        let resort = Resort(manifest: .init(id: "t", name: "Test", center: [10, 47], zoom: 12, bbox: [], attribution: ""),
                            pistes: [way("a", ref: "12", length: 1200, top: 2400, bottom: 2100),
                                     way("b", ref: "12", length: 800, top: 2100, bottom: 1900),
                                     way("c", ref: "12", length: 999, top: 2450, bottom: 2300, area: true),
                                     way("d", ref: "3", length: 500, top: 2000, bottom: 1950)],
                            lifts: [section("l1", length: 2000, bottom: 1400, top: 2000, duration: 400, capacity: 2400),
                                    section("l2", length: 1000, bottom: 2000, top: 2300, duration: 200, capacity: 2000)])

        let piste = resort.facts(forPisteGroup: "piste:12")
        #expect(piste.sections == 2)
        // Ohne Linien kein Profil: Dann zählt der längste einzelne Weg, nicht die Summe und nicht die Fläche.
        #expect(piste.length == 1200)
        #expect(piste.top == 2400 && piste.bottom == 2100)
        #expect(abs((piste.gradient ?? 0) - 25) < 0.001)
        #expect(piste.estimatedRunTime == 1200 / ElementFacts.typicalRunSpeed)

        let lift = resort.facts(forLiftGroup: "lift:A1")
        #expect(lift.sections == 2)
        #expect(lift.length == 3000)
        #expect(lift.drop == 900)
        #expect(lift.duration == 600)
        #expect(lift.speed == 5)
        #expect(lift.capacity == 2000)
    }
}
