import Foundation

/// Ein Winter: 1. Juli bis 30. Juni. Fasst Skitage zu „Winter 2026/27“ zusammen.
nonisolated struct SkiSeason: Hashable, Comparable, Sendable, Identifiable {
    /// Jahr, in dem der Winter beginnt (2026 für 2026/27).
    let startYear: Int
    var id: Int { startYear }

    /// Ab diesem Monat zählt ein Tag zum nächsten Winter.
    static let firstMonth = 7

    init(startYear: Int) { self.startYear = startYear }

    init(containing date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month], from: date)
        let year = c.year ?? 2026
        startYear = (c.month ?? 1) >= Self.firstMonth ? year : year - 1
    }

    /// „2026/27“
    var name: String { "\(startYear)/" + String(format: "%02d", (startYear + 1) % 100) }

    static func < (a: SkiSeason, b: SkiSeason) -> Bool { a.startYear < b.startYear }

    /// Alle Winter mit mindestens einem Tag, der neueste zuerst.
    static func all(in dates: [Date], calendar: Calendar = .current) -> [SkiSeason] {
        Set(dates.map { SkiSeason(containing: $0, calendar: calendar) }).sorted(by: >)
    }
}

/// Welche Tage ein Bildschirm zusammenzählt.
nonisolated enum SeasonFilter: Hashable, Sendable {
    /// Der neueste Winter mit Skitagen (Standard).
    case latest
    case season(SkiSeason)
    case all

    /// Der gemeinte Winter; nil = alle Winter zusammen.
    func resolve(in seasons: [SkiSeason]) -> SkiSeason? {
        switch self {
        case .latest: seasons.max()
        case .season(let s): seasons.contains(s) ? s : seasons.max()
        case .all: nil
        }
    }

    func includes(_ date: Date, seasons: [SkiSeason], calendar: Calendar = .current) -> Bool {
        guard let season = resolve(in: seasons) else { return true }
        return SkiSeason(containing: date, calendar: calendar) == season
    }
}
