import Foundation
import Testing
@testable import Skitracker

struct SkiTripTests {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Vienna")!; return c }
    private func day(_ month: Int, _ day: Int, hour: Int = 9) -> (id: UUID, date: Date) {
        (UUID(), calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!)
    }

    @Test func daysCloseTogetherFormATrip() {
        // 27. ist drei Tage nach dem 24. (zwei Ruhetage), das Wochenende im Jänner steht für sich.
        let days = [day(12, 21), day(12, 22), day(12, 24), day(12, 27), day(1, 10)]
        let trips = SkiTrip.all(in: days.shuffled(), calendar: calendar)
        #expect(trips.count == 1)
        #expect(trips.first?.dayIDs == days.prefix(4).map(\.id))
        #expect(trips.first?.calendarDays(calendar) == 7)
    }

    @Test func singleDaysAndWeeklySkiingAreNoTrip() {
        #expect(SkiTrip.all(in: [day(1, 3), day(1, 10), day(1, 17)], calendar: calendar).isEmpty)
        // zwei Aufzeichnungen am selben Tag
        #expect(SkiTrip.all(in: [day(1, 3), day(1, 3, hour: 14)], calendar: calendar).isEmpty)
    }

    @Test func newestTripComesFirstAndKeepsItsID() {
        let a = [day(1, 3), day(1, 4)], b = [day(2, 7), day(2, 8)]
        let trips = SkiTrip.all(in: a + b, calendar: calendar)
        #expect(trips.map(\.id) == [b[0].id, a[0].id])
        #expect(SkiTrip.all(in: a + b + [day(2, 9)], calendar: calendar).first?.id == b[0].id)
    }

    @Test func summaryAddsUpAndFindsNewPistes() {
        var builder = SegmentDetectorTests.Builder()
        builder.lift(); builder.run()
        var segments = SegmentDetector.detect(builder.points)
        for i in segments.indices where segments[i].kind == .run {
            segments[i].matches = [ElementMatch(key: "piste:7", startIndex: segments[i].startIndex, endIndex: segments[i].endIndex, distance: 900)]
        }
        let ids = [UUID(), UUID()]
        let inputs = ids.enumerated().map { i, id in
            RecordBook.DayInput(id: id, date: Date(timeIntervalSince1970: Double(i) * 86_400), segments: segments, maxAltitude: 2500, descent: 500)
        }
        let s = TripSummary(inputs: inputs, distances: [:], topSpeeds: [ids[0]: 12, ids[1]: 20], known: ["piste:1"])
        #expect(s.descent == 1000)
        #expect(s.topSpeed == 20)
        #expect(s.runs == 2)
        #expect(s.pistes == ["piste:7": 2])
        #expect(s.newPistes == ["piste:7"])
        #expect(abs(SegmentKind.allCases.map(s.share).reduce(0, +) - 1) < 1e-9)
    }
}
