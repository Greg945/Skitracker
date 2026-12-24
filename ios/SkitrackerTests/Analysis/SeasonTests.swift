import Foundation
import Testing
@testable import Skitracker

struct SeasonTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    @Test func winterRunsFromJulyToJune() {
        #expect(SkiSeason(containing: date(2026, 12, 23), calendar: calendar).name == "2026/27")
        #expect(SkiSeason(containing: date(2027, 4, 30), calendar: calendar).name == "2026/27")
        #expect(SkiSeason(containing: date(2027, 6, 30), calendar: calendar).startYear == 2026)
        #expect(SkiSeason(containing: date(2027, 7, 1), calendar: calendar).startYear == 2027)
        #expect(SkiSeason(startYear: 2099).name == "2099/00")
    }

    @Test func filterPicksTheRightDays() {
        let days = [date(2025, 1, 5), date(2025, 3, 1), date(2026, 12, 20)]
        let seasons = SkiSeason.all(in: days, calendar: calendar)
        #expect(seasons.map(\.startYear) == [2026, 2024])
        #expect(days.filter { SeasonFilter.latest.includes($0, seasons: seasons, calendar: calendar) }.count == 1)
        #expect(days.filter { SeasonFilter.season(.init(startYear: 2024)).includes($0, seasons: seasons, calendar: calendar) }.count == 2)
        #expect(days.filter { SeasonFilter.all.includes($0, seasons: seasons, calendar: calendar) }.count == 3)
        // Gelöschter Winter: zurück auf den neuesten.
        #expect(SeasonFilter.season(.init(startYear: 2020)).resolve(in: seasons)?.startYear == 2026)
        #expect(SeasonFilter.latest.resolve(in: []) == nil)
    }

    /// Rekord „Meiste Höhenmeter an einem Tag“ zeigt dieselbe Zahl wie die Tagesliste.
    @Test func dayRecordUsesTheDescentOfTheDay() {
        let run = Segment(kind: .run, start: .now, end: .now.addingTimeInterval(60), startIndex: 0, endIndex: 1, descent: 2835)
        let book = RecordBook(days: [.init(id: UUID(), date: .now, segments: [run], maxAltitude: nil, descent: 2889)])
        #expect(book.entry(.mostDescentDay)?.value == 2889)
        #expect(book.totalDescent == 2889)
        #expect(book.entry(.biggestRunDescent)?.value == 2835)
        let old = RecordBook(days: [.init(id: UUID(), date: .now, segments: [run], maxAltitude: nil)])
        #expect(old.entry(.mostDescentDay)?.value == 2835)
    }

    @Test func dayStandingRanksWithinTheWinter() throws {
        #expect(DayStanding(descent: 5000, others: [4000]) == nil)
        #expect(DayStanding(descent: 5000, others: [4000, 0]) == nil)   // Tag ohne Abfahrt zählt nicht
        let best = try #require(DayStanding(descent: 6000, others: [4000, 6000 - 1, 5001]))
        #expect(best.rank == 1 && best.count == 4)
        #expect(best.text == "Meiste Höhenmeter von 4 Tagen · 20 % über deinem Schnitt")
        let low = try #require(DayStanding(descent: 3000, others: [4000, 6000]))
        #expect(low.text == "Rang 3 von 3 Tagen · 40 % unter deinem Schnitt")
        #expect(try #require(DayStanding(descent: 5100, others: [4000, 6000])).text == "Rang 2 von 3 Tagen · wie dein Schnitt")
    }
}
