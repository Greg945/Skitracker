import Foundation

/// Busplan im Tal für einen Winter (`<id>.bus.json`, Format siehe `docs/formats.md`). Zeiten in Minuten ab Mitternacht, Ortszeit.
nonisolated struct BusPlan: Codable, Sendable {
    struct Stop: Codable, Hashable, Sendable, Identifiable {
        var name: String
        var lat: Double?
        var lon: Double?

        var id: String { name }
        var point: GeoPoint? {
            guard let lat, let lon else { return nil }
            return GeoPoint(latitude: lat, longitude: lon)
        }
    }

    struct Trip: Codable, Sendable {
        var line: String
        var service: String
        /// Je Halt die Nummer in `stops` und die Minute.
        var calls: [[Int]]
        /// Nach dem ersten Halt nur noch aussteigen.
        var exitOnly: Bool?
    }

    struct Call: Hashable, Sendable {
        var stop: String
        var minute: Int
    }

    /// Eine Fahrt vom gewählten Einstieg bis zum Ausstieg.
    struct Journey: Hashable, Sendable, Identifiable {
        var line: String
        var calls: [Call]

        var departure: Int { calls.first?.minute ?? 0 }
        var arrival: Int { calls.last?.minute ?? 0 }
        var id: String { "\(line)-\(departure)-\(arrival)" }
    }

    var asOf: String
    var source: String
    var url: URL
    /// Erster und letzter Tag, für den der Plan gilt („2026-11-26“).
    var start: String
    var end: String
    /// Haltestelle, an der man vom Berg kommt (Vorschlag).
    var valley: String
    var stops: [Stop]
    /// Je Verkehrstage-Kennung ein Zeichen pro Tag ab `start`: „1“ = fährt.
    var services: [String: String]
    var trips: [Trip]

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna") ?? .current
        return c
    }()

    private static func day(_ text: String) -> Date? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// Tag ab `start`, nil außerhalb des Plans.
    private func index(of date: Date) -> Int? {
        guard let first = Self.day(start), let last = Self.day(end) else { return nil }
        let day = Self.calendar.startOfDay(for: date)
        guard day >= first, day <= last else { return nil }
        return Self.calendar.dateComponents([.day], from: first, to: day).day
    }

    func covers(_ date: Date) -> Bool { index(of: date) != nil }

    /// Alle direkten Fahrten an diesem Tag, nach Abfahrt sortiert.
    func journeys(from: String, to: String, on date: Date) -> [Journey] {
        guard let a = stops.firstIndex(where: { $0.name == from }), let b = stops.firstIndex(where: { $0.name == to }),
              let day = index(of: date) else { return [] }
        let running = Set(services.filter { $0.value.utf8.dropFirst(day).first == UInt8(ascii: "1") }.keys)
        var seen = Set<String>()   // zwei Busse zur selben Minute = eine Zeile
        return trips.compactMap { trip -> Journey? in
            guard running.contains(trip.service),
                  let i = trip.calls.firstIndex(where: { $0[0] == a }), let j = trip.calls.firstIndex(where: { $0[0] == b }),
                  i < j, trip.exitOnly != true || i == 0 else { return nil }
            return Journey(line: trip.line, calls: trip.calls[i...j].map { Call(stop: stops[$0[0]].name, minute: $0[1]) })
        }
        .sorted { ($0.departure, $0.arrival) < ($1.departure, $1.arrival) }
        .filter { seen.insert($0.id).inserted }
    }

    /// Nächste Haltestelle zu einem Ort, höchstens `within` Meter entfernt.
    func nearestStop(to point: GeoPoint, within: Double = 2000) -> Stop? {
        stops.compactMap { s in s.point.map { (stop: s, distance: GeoMath.distance(point, $0)) } }
            .filter { $0.distance <= within }
            .min { $0.distance < $1.distance }?.stop
    }

    /// „07:05“
    static func clock(_ minute: Int) -> String {
        let h = minute / 60 % 24, m = minute % 60
        return (h < 10 ? "0" : "") + "\(h):" + (m < 10 ? "0" : "") + "\(m)"
    }

    static func minute(of date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
