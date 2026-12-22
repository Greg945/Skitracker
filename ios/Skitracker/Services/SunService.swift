import Foundation
import Observation

/// Sonne auf den Pisten: baut den Berghorizont einmal im Hintergrund auf und hält den aktuellen Stand für
/// Karte und Pistenplan. Rechnet nur, solange eine Ansicht `run()` laufen lässt (sichtbar, App im Vordergrund),
/// und komplett offline.
@Observable
final class SunService {
    /// Aktueller Stand, nil solange noch nichts berechnet ist.
    private(set) var snapshot: SunSnapshot?
    /// Am Zeitregler gewählte Uhrzeit; nil = jetzt (Regler zu). Wird nicht gespeichert.
    private(set) var preview: Date?
    /// Sonne auf Karte und Pistenplan zeigen.
    var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: Self.key)
            if !isOn { preview = nil }
        }
    }

    static let key = "mapSun"
    /// So oft wird der Stand erneuert (die Sonne wandert in 5 Minuten gut 1° weiter).
    static let refreshInterval: TimeInterval = 300
    /// Ältere Wetterdaten sagen nichts mehr über die Wolken von jetzt.
    static let maxWeatherAge: TimeInterval = 2 * 3600

    /// Uhrzeit und Kalendertag gelten am Skigebiet, nicht in der Zeitzone des iPhones.
    static let timeZone = TimeZone(identifier: "Europe/Vienna") ?? .current
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }()

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let resort: Resort?
    @ObservationIgnored private let terrain: () -> (any ElevationModel)?
    @ObservationIgnored private var building: Task<SunExposure?, Never>?
    @ObservationIgnored private let fixedNow: Date?
    @ObservationIgnored private var updating = false

    init(resort: Resort?, defaults: UserDefaults = .standard, terrain: @escaping () -> (any ElevationModel)?) {
        self.resort = resort
        self.defaults = defaults
        self.terrain = terrain
        isOn = defaults.object(forKey: Self.key) as? Bool ?? true
        // UI-Test: `-sunTime 2026-12-22T11:00:00+01:00` hält die Uhr für die Sonne an.
        fixedNow = UserDefaults.standard.string(forKey: "sunTime").flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    var now: Date { fixedNow ?? .now }

    /// Hält `snapshot` aktuell, bis der umgebende Task endet.
    func run() async {
        while !Task.isCancelled {
            // Eine Auswahl von gestern sagt nichts mehr über heute.
            if let p = preview, !Self.calendar.isDate(p, inSameDayAs: now) { preview = nil }
            await update()
            try? await Task.sleep(for: .seconds(Self.refreshInterval))
        }
    }

    /// Rechnet für die gewählte Uhrzeit bzw. jetzt. Beim Ziehen am Regler kommen neue Zeiten schneller als
    /// Ergebnisse: Es läuft höchstens eine Rechnung, danach zählt nur die zuletzt gewählte Zeit.
    private func update() async {
        guard !updating else { return }
        updating = true
        defer { updating = false }
        guard let exposure = await exposure() else { return }
        var chosen: Date?
        repeat {
            chosen = preview
            let date = chosen ?? now
            let new = await Task.detached(priority: .userInitiated) { exposure.snapshot(at: date) }.value
            if new != snapshot { snapshot = new }
        } while chosen != preview
    }

    // MARK: Zeitregler

    /// Bereich des Reglers: heute von Sonnenaufgang bis -untergang.
    var daylight: DateInterval? {
        guard let c = resort?.manifest.center, c.count == 2 else { return nil }
        return SolarPosition.daylight(on: now, at: GeoPoint(latitude: c[1], longitude: c[0]), calendar: Self.calendar)
    }

    /// Regler öffnen: bei der aktuellen Uhrzeit, nachts bei der Mitte des Tages.
    func openPreview() {
        guard let day = daylight else { return }
        select(day.contains(now) ? now : day.start.addingTimeInterval(day.duration / 2))
    }

    /// Regler schließen, wieder jetzt zeigen.
    func closePreview() {
        preview = nil
        Task { await update() }
    }

    /// Uhrzeit wählen, gerundet auf 5 min.
    func select(_ date: Date) {
        let rounded = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 300).rounded() * 300)
        guard rounded != preview else { return }
        preview = rounded
        Task { await update() }
    }

    /// Sonnenzeiten einer Piste heute.
    func today(forGroup key: String) async -> SunDay? {
        guard let exposure = await exposure() else { return nil }
        let date = now, calendar = Self.calendar
        return await Task.detached(priority: .userInitiated) {
            exposure.day(forGroup: key, on: date, calendar: calendar)
        }.value
    }

    /// Einmal je App-Start, etwa eine Sekunde Rechenzeit.
    private func exposure() async -> SunExposure? {
        if let building { return await building.value }
        guard let resort, let terrain = terrain() else { return nil }
        let task = Task.detached(priority: .userInitiated) { () -> SunExposure? in SunExposure(resort: resort, terrain: terrain) }
        building = task
        return await task.value
    }

    /// Verdecken gerade Wolken die Sonne? Nur mit frischen Wetterdaten; ohne sie false.
    static func isOvercast(_ weather: ResortWeather?, now: Date) -> Bool {
        guard let w = weather, abs(now.timeIntervalSince(w.fetched)) < maxWeatherAge else { return false }
        return w.summit.current.code >= 3
    }
}
