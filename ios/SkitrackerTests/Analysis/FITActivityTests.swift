import Foundation
import Testing
@testable import Skitracker

struct FITActivityTests {
    private func activity(_ sport: FITActivity.Sport = .ski) -> FITActivity {
        var b = SegmentDetectorTests.Builder()
        b.lift(); b.run(); b.stand(60)
        return FITActivity(points: b.points, sport: sport, distance: 5432.1, ascent: 410, descent: 402, maxSpeed: 17.5)
    }

    /// Kleiner Leser nur für den Test: Nachrichtennummer und Werte je Feld.
    private func messages(_ data: Data) -> [(number: Int, fields: [Int: Int64])] {
        let b = [UInt8](data)
        func int(_ at: Int, _ size: Int) -> Int64 { (0..<size).reduce(0) { $0 | Int64(b[at + $1]) << (8 * $1) } }
        var i = Int(b[0]), out: [(Int, [Int: Int64])] = []
        var definitions: [UInt8: (Int, [(Int, Int, UInt8)])] = [:]
        while i < b.count - 2 {
            let header = b[i], local = header & 0x0F
            i += 1
            if header & 0x40 != 0 {
                let count = Int(b[i + 4])
                definitions[local] = (Int(int(i + 2, 2)), (0..<count).map { (Int(b[i + 5 + $0 * 3]), Int(b[i + 6 + $0 * 3]), b[i + 7 + $0 * 3]) })
                i += 5 + count * 3
            } else {
                let (number, fields) = definitions[local]!
                var values: [Int: Int64] = [:]
                for (field, size, type) in fields {
                    let raw = int(i, size)
                    values[field] = type == 0x85 ? Int64(Int32(truncatingIfNeeded: raw)) : raw
                    i += size
                }
                out.append((number, values))
            }
        }
        return out
    }

    @Test func headerAndChecksumsAreValid() throws {
        let bytes = [UInt8](try #require(activity().data()))
        #expect(bytes[0] == 14)
        #expect(String(decoding: bytes[8..<12], as: UTF8.self) == ".FIT")
        #expect(bytes[4..<8].enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) } == bytes.count - 16)
        // Eine Prüfsumme über Daten samt ihrer Prüfsumme ergibt 0.
        #expect(FITActivity.crc(bytes[0..<14]) == 0)
        #expect(FITActivity.crc(bytes) == 0)
    }

    @Test(arguments: [(FITActivity.Sport.ski, Int64(13)), (.snowboard, 14)])
    func sessionCarriesSportAndNumbersOfTheDay(sport: FITActivity.Sport, value: Int64) throws {
        let a = activity(sport)
        let all = messages(try #require(a.data()))
        #expect(all.first?.number == 0 && all.last?.number == 34)
        let session = try #require(all.first { $0.number == 18 }).fields
        #expect(session[5] == value)
        #expect(session[9] == 543_210)
        #expect(session[22] == 410 && session[23] == 402)
        #expect(session[15] == 17_500)
    }

    @Test func recordsFollowTheTrack() throws {
        let a = activity()
        let records = messages(try #require(a.data())).filter { $0.number == 20 }.map(\.fields)
        #expect(records.count == a.points.count)
        let first = try #require(records.first), last = try #require(records.last), p = try #require(a.points.first)
        #expect(abs(Double(first[0]!) * 180 / 2_147_483_648 - p.coordinate.latitude) < 1e-6)
        #expect(abs(Double(first[1]!) * 180 / 2_147_483_648 - p.coordinate.longitude) < 1e-6)
        #expect(abs(Double(first[2]!) / 5 - 500 - p.altitude) <= 0.11)
        #expect(Double(first[253]!) + FITActivity.epoch == p.timestamp.timeIntervalSince1970.rounded(.down))
        // Zeit steigt immer, Strecke nie rückwärts und am Ende die des Tages
        #expect(zip(records, records.dropFirst()).allSatisfy { $0[253]! < $1[253]! && $0[5]! <= $1[5]! })
        #expect(last[5] == 543_210)
    }

    @Test func severalPointsInOneSecondBecomeOne() throws {
        var a = activity()
        let extra = a.points.map { p in var q = p; q.timestamp += 0.3; return q }
        a.points = zip(a.points, extra).flatMap { [$0, $1] }
        let records = messages(try #require(a.data())).filter { $0.number == 20 }
        #expect(records.count == a.points.count / 2)
        #expect(records.last?.fields[5] == 543_210)
    }

    @Test func tooFewPointsGiveNoFile() {
        var a = activity()
        a.points = Array(a.points.prefix(1))
        #expect(a.data() == nil)
        a.points = []
        #expect(a.data() == nil)
    }

    @Test func fileNameHasDateAndTime() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Vienna"))
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-28T08:05:00Z"))
        #expect(FITActivity.fileName(for: date, timeZone: zone) == "Skitag_2026-12-28_0905.fit")
    }
}
