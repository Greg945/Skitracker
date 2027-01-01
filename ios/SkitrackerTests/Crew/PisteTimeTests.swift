import Foundation
import Testing
@testable import Skitracker

/// Zeitvergleich mit Freunden auf derselben Piste. Wie `PisteTimeTest.kt`.
@MainActor
struct PisteTimeTests {
    private let key = "piste:11"
    private let resort: Resort
    private let line: [PisteProfile.Sample]

    init() throws {
        let resort = try ResortLoader().load("ischgl")
        self.resort = resort
        var tuning = PisteProfile.Tuning()
        tuning.maxProfiles = 1
        line = PisteProfile.all(for: resort.pistes.filter { $0.groupKey == "piste:11" }, terrain: nil, tuning: tuning).first?.samples ?? []
    }

    /// Fahrt entlang der Piste von `from` bis `to` (Anteile), `speed` in m/s je Anteil.
    private func ride(from: Double = 0, to: Double = 1, speed: (Double) -> Double) -> [TrackPoint] {
        var t = 1_800_000_000.0
        let total = line.last?.distance ?? 1
        return line.filter { (from...to).contains($0.distance / total) }.map { s in
            let v = speed(s.distance / total)
            defer { t += 20 / v }
            return TrackPoint(timestamp: Date(timeIntervalSince1970: t), coordinate: s.coordinate, altitude: s.altitude, speed: v, horizontalAccuracy: 5)
        }
    }

    private func time(from: Double = 0, to: Double = 1, speed: (Double) -> Double) throws -> PisteTime {
        var course = PisteTime.Course(resort: resort)
        let time = course.time(key, ride(from: from, to: to, speed: speed)[...])
        return try #require(time)
    }

    @Test func measuresBetweenTheStations() throws {
        let t = try time { _ in 10 }
        #expect(t.first == 0 && t.splits.count == 10 && t.topSpeed == 36)
        #expect(abs(t.seconds - Double(t.length) * 0.9 / 10) < 3)
    }

    @Test func comparesOnlyTheCommonStretch() throws {
        let d = try #require(try time(from: 0.2) { _ in 10 }.duel(against: try time(to: 0.9) { _ in 8 }))
        #expect(abs(d.gap - d.length * (1 / 10.0 - 1 / 8.0)) < 3)
        #expect(abs(d.mine - d.length / 10) < 3)
    }

    @Test func saysWhereTimeWasLost() throws {
        let d = try #require(try time { $0 > 0.7 ? 6 : 12 }.duel(against: try time { _ in 12 }))
        #expect(d.worst?.part == .bottom)
        #expect(d.best == nil)
        #expect(abs(d.gap - d.parts.reduce(0) { $0 + $1.gap }) < 0.05)
    }

    @Test func ignoresShortPartsAndOtherLines() throws {
        var course = PisteTime.Course(resort: resort)
        let half = course.time(key, ride(to: 0.5) { _ in 10 }[...]), unknown = course.time("piste:gibtsnicht", ride { _ in 10 }[...])
        #expect(half == nil && unknown == nil)
        var other = try time { _ in 9 }
        other.length = 10
        #expect(try time { _ in 10 }.duel(against: other) == nil)
    }

    @Test func keepsTheBetterRide() throws {
        let slow = try time { _ in 8 }, fast = try time { _ in 11 }
        #expect(PisteTime.merge([[key: slow], [key: fast], [key: slow]])[key] == fast)
    }

    @Test func survivesTheWayToFriends() throws {
        var book = RatingBook()
        book.times = [key: try time { _ in 10 }]
        let shared = try #require(book.shared(at: .distantPast))
        #expect(try JSONDecoder().decode(RatingBook.self, from: JSONEncoder().encode(shared)) == book)
        // Kaputte Einträge reißen die anderen nicht mit.
        let broken = #"{"times":{"a":{"i":0,"l":900,"s":[0,5,3],"t":1,"v":3},"b":{"i":8,"l":900,"s":[0,5,9]},"c":{"i":0,"l":900,"s":[0,50],"t":1,"v":30}}}"#
        #expect(try JSONDecoder().decode(RatingBook.self, from: Data(broken.utf8)).times.keys.sorted() == ["c"])
        #expect(!String(decoding: try JSONEncoder().encode(RatingBook()), as: UTF8.self).contains("times"))
    }

    @Test func dropsTimesBeforeComments() throws {
        let t = try time { _ in 10 }
        var book = RatingBook()
        for i in 1...150 {
            book.ratings["piste:\(i)"] = PisteRating(stars: 5, note: String(repeating: "x", count: 100), at: Date(timeIntervalSince1970: 1))
            var own = t
            own.t = i
            book.times["piste:\(i)"] = own
        }
        let shared = try #require(book.shared(at: .distantPast))
        #expect(shared.ratings == book.ratings)
        #expect((1...149).contains(shared.times.count) && shared.times["piste:150"] != nil)
        #expect(try JSONEncoder().encode(shared).count <= RatingBook.maxBytes)
    }

    @Test func demoFriendHasTimes() throws {
        var course = PisteTime.Course(resort: resort)
        let times = DemoFriend.times(course: &course)
        #expect(times.count >= 8)
        for t in times.values { #expect(try JSONDecoder().decode(PisteTime.self, from: JSONEncoder().encode(t)) == t) }
    }
}
