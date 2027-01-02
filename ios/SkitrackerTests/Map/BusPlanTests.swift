import Foundation
import Testing
@testable import Skitracker

struct BusPlanTests {
    private func departures(_ from: String, _ to: String, _ year: Int, _ month: Int, _ day: Int) throws -> [String] {
        let plan = try #require(ResortLoader().bus("ischgl"))
        let date = try #require(BusPlan.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
        return plan.journeys(from: from, to: to, on: date).map { "\($0.line) \(BusPlan.clock($0.departure))-\(BusPlan.clock($0.arrival))" }
    }

    /// Stichproben aus den PDFs: Kurse 151 und 197 der Linie 12, 125 der Linie 260.
    @Test func matchesPrintedPlan() throws {
        let list = try departures("Ischgl Silvrettabahn", "Galtür Dorfplatz", 2027, 1, 2)
        #expect(list.contains("12 13:52-14:05"))
        #expect(list.contains("12 17:22-17:35"))
        #expect(list.contains("260 13:07-13:23"))
        #expect(list.last == "260 20:37-20:53")
    }

    @Test func serviceDays() throws {
        #expect(try departures("Galtür Tschafein", "Galtür Dorfplatz", 2027, 1, 2).filter { $0.hasPrefix("12 08:51") }.count == 1)
        #expect(try departures("Galtür Tschafein", "Galtür Dorfplatz", 2027, 1, 3).filter { $0.hasPrefix("12 08:51") }.count == 1)
        #expect(try departures("Galtür Wirl/Birkhahnbahn", "Galtür Dorfplatz", 2027, 1, 6).contains("12 20:05-20:10"))
        #expect(try departures("Ischgl Silvrettabahn", "Galtür Dorfplatz", 2027, 5, 3).isEmpty)
    }

    @Test func wholeTimetable() throws {
        let plan = try #require(ResortLoader().bus("ischgl"))
        let date = try #require(BusPlan.calendar.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 12)))
        #expect(plan.lines == ["12", "260"])
        #expect(plan.destination(line: "12", up: true) == "Galtür")
        #expect(plan.destination(line: "12", up: false) == "Ischgl")
        #expect(plan.destination(line: "260", up: false) == "Landeck")
        for line in plan.lines {
            for up in [true, false] {
                let table = plan.timetable(line: line, up: up, on: date)
                #expect(!table.trips.isEmpty)
                #expect(table.trips.allSatisfy { $0.count == table.stops.count })
                // In jeder Spalte steigen die Zeiten, in jeder Zeile stehen die Fahrten nacheinander.
                for trip in table.trips { let times = trip.compactMap { $0 }; #expect(times == times.sorted()) }
                for row in table.stops.indices { let times = table.trips.compactMap { $0[row] }; #expect(times == times.sorted(), "\(line) \(table.stops[row])") }
            }
        }
        #expect(plan.timetable(line: "12", up: true, on: date.addingTimeInterval(-200 * 86_400)).trips.isEmpty)
    }

    @Test func nearestStop() throws {
        let plan = try #require(ResortLoader().bus("ischgl"))
        #expect(plan.nearestStop(to: GeoPoint(latitude: 46.9684, longitude: 10.1873))?.name == "Galtür Dorfplatz")
        #expect(plan.nearestStop(to: GeoPoint(latitude: 48.1, longitude: 11.5)) == nil)
    }
}
