import Foundation
import Testing
@testable import Skitracker

struct MonthGroupTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Vienna")!; return c }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func groupsByMonthAndKeepsTheOrder() {
        let days = [date(2027, 1, 17), date(2027, 1, 1, 0), date(2026, 12, 31, 23), date(2026, 12, 5), date(2026, 1, 9)]
        let groups = MonthGroup.groups(days, calendar: calendar) { $0 }
        #expect(groups.map(\.items.count) == [2, 2, 1])   // Jänner 2026 und 2027 sind verschiedene Monate
        #expect(groups.flatMap(\.items) == days)
        #expect(groups[0].id == date(2027, 1, 1, 0))
        #expect(Set(groups.map(\.id)).count == 3)
    }

    @Test func emptyListHasNoGroups() {
        #expect(MonthGroup.groups([Date](), calendar: calendar) { $0 }.isEmpty)
    }
}
