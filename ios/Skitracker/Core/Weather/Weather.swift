import Foundation

/// Wetter für Tal und Berg eines Skigebiets (Open-Meteo, kostenlos, ohne Schlüssel).
/// Wird nach dem Laden gespeichert, damit es auch ohne Netz (Funkloch am Berg) sichtbar bleibt.
nonisolated struct ResortWeather: Codable, Hashable, Sendable {
    struct Place: Codable, Hashable, Sendable {
        var name: String
        var elevation: Double
        var current: Current
        var days: [Day]
        /// Stundenwerte; fehlt in älteren Zwischenspeichern.
        var hours: [Hour]?
    }

    struct Hour: Codable, Hashable, Sendable, Identifiable {
        var time: Date
        var temperature: Double
        var code: Int
        /// km/h
        var gusts: Double
        /// cm in dieser Stunde
        var snowfall: Double
        /// m
        var visibility: Double?
        /// m über Meer
        var freezingLevel: Double?
        var id: Date { time }
    }

    struct Current: Codable, Hashable, Sendable {
        var time: Date
        var temperature: Double
        var code: Int
        /// km/h
        var wind: Double
        var gusts: Double
    }

    struct Day: Codable, Hashable, Sendable, Identifiable {
        var date: Date
        var code: Int
        var maxTemperature: Double
        var minTemperature: Double
        /// cm Neuschnee
        var snowfall: Double
        /// Stunden Sonne
        var sunshine: Double
        /// km/h
        var maxGusts: Double
        var id: Date { date }
    }

    var fetched: Date
    var valley: Place
    var summit: Place
}

nonisolated extension ResortWeather.Place {
    /// Stunden, in denen man Ski fährt (Ortszeit).
    static let skiHours = 8...17

    /// Die nächsten Skistunden ab jetzt (die laufende zählt mit), nur von einem Tag: abends und nachts der nächste.
    func nextHours(from now: Date, count: Int = 10, timeZone: TimeZone = TimeZone(identifier: "Europe/Vienna") ?? .current) -> [ResortWeather.Hour] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let ahead = (hours ?? []).filter { $0.time > now.addingTimeInterval(-3600) && Self.skiHours.contains(calendar.component(.hour, from: $0.time)) }
        guard let first = ahead.first else { return [] }
        return Array(ahead.filter { calendar.isDate($0.time, inSameDayAs: first.time) }.prefix(count))
    }

    /// Tage ab heute: Ohne Netz ist die gespeicherte Vorhersage älter, und vergangene Tage interessieren nicht mehr.
    func upcomingDays(from now: Date) -> [ResortWeather.Day] { days.filter { $0.date > now.addingTimeInterval(-86_400) } }
}

/// Was das Wetter fürs Skifahren heißt, in einem Satz (nur wenn es etwas zu sagen gibt).
nonisolated enum MountainOutlook {
    /// Unter dieser Sichtweite sieht man die nächste Pistenmarkierung kaum, m.
    static let poorVisibility = 500.0
    /// Ab diesen Böen stellen Seilbahnen oft auf langsam oder zu, km/h.
    static let strongGusts = 60.0

    static func hint(_ hours: [ResortWeather.Hour], elevation: Double, format: (Date) -> String) -> String? {
        if let h = hours.first(where: { $0.gusts >= strongGusts }) {
            return String(localized: "Ab \(format(h.time)) Böen bis \(Int((hours.map(\.gusts).max() ?? h.gusts).rounded())) km/h, Lifte können stehen.")
        }
        if let h = hours.first(where: { ($0.visibility ?? .infinity) < poorVisibility }) {
            return String(localized: "Ab \(format(h.time)) schlechte Sicht am Berg (unter \(Int(poorVisibility)) m).")
        }
        let snow = hours.reduce(0) { $0 + $1.snowfall }
        if snow >= 3 { return String(localized: "\(Int(snow.rounded())) cm Neuschnee bis zum Abend.") }
        return nil
    }
}

/// Wo das Wetter abgefragt wird: tiefste Talstation und höchste Bergstation des Skigebiets.
nonisolated struct WeatherPoints: Hashable, Sendable {
    var valley: GeoPoint
    var valleyElevation: Double
    var summit: GeoPoint
    var summitElevation: Double

    init?(resort: Resort) {
        let bases = resort.lifts.compactMap { l in l.bottomElevation.flatMap { e in l.line.first.map { ($0, e) } } }
        let tops = resort.lifts.compactMap { l in l.topElevation.flatMap { e in l.line.last.map { ($0, e) } } }
        guard let low = bases.min(by: { $0.1 < $1.1 }), let high = tops.max(by: { $0.1 < $1.1 }) else { return nil }
        valley = low.0; valleyElevation = low.1
        summit = high.0; summitElevation = high.1
    }

    init(valley: GeoPoint, valleyElevation: Double, summit: GeoPoint, summitElevation: Double) {
        self.valley = valley; self.valleyElevation = valleyElevation
        self.summit = summit; self.summitElevation = summitElevation
    }
}

/// Antwort von Open-Meteo lesen (zwei Orte in einer Abfrage → JSON-Array).
nonisolated enum OpenMeteo {
    /// Ausführlich in den Einstellungen unter „Quellen und Lizenzen“, an der Karte nur der Name.
    static let attribution = "Wetterdaten: Open-Meteo.com (CC BY 4.0)"
    static let shortAttribution = "Open-Meteo.com"

    /// So viele Tage zeigt die Karte.
    static let forecastDays = 10
    /// Stundenwerte nur für die ersten Tage: Danach sind sie geraten, und niemand soll sie für bare Münze nehmen.
    static let hourlyDays = 3
    /// Ab diesem Tag (0 = heute) ist die Vorhersage nur noch ein grober Trend.
    static let trendFrom = 5

    static func url(for p: WeatherPoints, timeZone: String = "Europe/Vienna") -> URL {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        func f(_ v: Double, _ d: Int = 4) -> String { String(format: "%.\(d)f", v) }
        c.queryItems = [
            .init(name: "latitude", value: "\(f(p.valley.latitude)),\(f(p.summit.latitude))"),
            .init(name: "longitude", value: "\(f(p.valley.longitude)),\(f(p.summit.longitude))"),
            .init(name: "elevation", value: "\(f(p.valleyElevation, 0)),\(f(p.summitElevation, 0))"),
            .init(name: "current", value: "temperature_2m,weather_code,wind_speed_10m,wind_gusts_10m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,snowfall_sum,sunshine_duration,wind_gusts_10m_max"),
            .init(name: "hourly", value: "temperature_2m,weather_code,wind_gusts_10m,snowfall,visibility,freezing_level_height"),
            .init(name: "forecast_days", value: "\(forecastDays)"),
            .init(name: "timezone", value: timeZone),
        ]
        return c.url!
    }

    private struct Raw: Decodable {
        var elevation: Double
        var utc_offset_seconds: Int
        var current: RawCurrent
        var daily: RawDaily
        var hourly: RawHourly?
    }
    private struct RawHourly: Decodable {
        var time: [String]
        var temperature_2m: [Double?]
        var weather_code: [Int?]
        var wind_gusts_10m: [Double?]
        var snowfall: [Double?]
        var visibility: [Double?]?
        var freezing_level_height: [Double?]?
    }
    private struct RawCurrent: Decodable {
        var time: String
        var temperature_2m: Double
        var weather_code: Int
        var wind_speed_10m: Double
        var wind_gusts_10m: Double
    }
    private struct RawDaily: Decodable {
        var time: [String]
        var weather_code: [Int?]
        var temperature_2m_max: [Double?]
        var temperature_2m_min: [Double?]
        var snowfall_sum: [Double?]
        var sunshine_duration: [Double?]
        var wind_gusts_10m_max: [Double?]
    }

    static func parse(_ data: Data, fetched: Date = .now) throws -> ResortWeather {
        let raws = try JSONDecoder().decode([Raw].self, from: data)
        guard raws.count == 2 else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "2 Orte erwartet")) }
        func place(_ r: Raw, _ name: String) -> ResortWeather.Place {
            let tz = TimeZone(secondsFromGMT: r.utc_offset_seconds) ?? .current
            let minute = DateFormatter()
            minute.locale = Locale(identifier: "en_US_POSIX"); minute.timeZone = tz
            minute.dateFormat = "yyyy-MM-dd'T'HH:mm"
            let day = DateFormatter()
            day.locale = minute.locale; day.timeZone = tz
            day.dateFormat = "yyyy-MM-dd"
            let d = r.daily
            let days: [ResortWeather.Day] = d.time.indices.compactMap { i in
                guard let date = day.date(from: d.time[i]) else { return nil }
                return .init(date: date, code: d.weather_code[i] ?? 0,
                             maxTemperature: d.temperature_2m_max[i] ?? 0, minTemperature: d.temperature_2m_min[i] ?? 0,
                             snowfall: d.snowfall_sum[i] ?? 0, sunshine: (d.sunshine_duration[i] ?? 0) / 3600,
                             maxGusts: d.wind_gusts_10m_max[i] ?? 0)
            }
            let hours: [ResortWeather.Hour]? = r.hourly.map { h in
                h.time.indices.prefix(hourlyDays * 24).compactMap { i in
                    guard let time = minute.date(from: h.time[i]), i < h.temperature_2m.count, let t = h.temperature_2m[i] else { return nil }
                    func value(_ list: [Double?]?) -> Double? { list.flatMap { i < $0.count ? $0[i] : nil } }
                    return .init(time: time, temperature: t, code: (i < h.weather_code.count ? h.weather_code[i] : nil) ?? 0,
                                 gusts: value(h.wind_gusts_10m) ?? 0, snowfall: value(h.snowfall) ?? 0,
                                 visibility: value(h.visibility), freezingLevel: value(h.freezing_level_height))
                }
            }
            let c = r.current
            return .init(name: name, elevation: r.elevation,
                         current: .init(time: minute.date(from: c.time) ?? fetched, temperature: c.temperature_2m,
                                        code: c.weather_code, wind: c.wind_speed_10m, gusts: c.wind_gusts_10m),
                         days: days, hours: hours)
        }
        return ResortWeather(fetched: fetched, valley: place(raws[0], "Tal"), summit: place(raws[1], "Berg"))
    }
}

/// WMO-Wettercode → Text und SF-Symbol.
nonisolated enum WeatherCode {
    static func title(_ code: Int) -> String {
        switch code {
        case 0: "Sonnig"
        case 1: "Überwiegend sonnig"
        case 2: "Teilweise bewölkt"
        case 3: "Bedeckt"
        case 45, 48: "Nebel"
        case 51, 53, 55, 56, 57: "Nieselregen"
        case 61, 63, 65, 66, 67, 80, 81, 82: "Regen"
        case 71, 73, 75, 77, 85, 86: "Schneefall"
        case 95, 96, 99: "Gewitter"
        default: "Unbekannt"
        }
    }

    static func symbol(_ code: Int) -> String {
        switch code {
        case 0: "sun.max.fill"
        case 1: "sun.min.fill"
        case 2: "cloud.sun.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55, 56, 57: "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 95, 96, 99: "cloud.bolt.fill"
        default: "questionmark"
        }
    }

    /// Hinweis für Skifahrer (Sturm, Nebel, Neuschnee).
    static func hint(_ day: ResortWeather.Day) -> String? {
        if day.maxGusts >= 70 { return "Sturm am Berg: Lifte können stehen." }
        if day.snowfall >= 10 { return "Neuschnee: \(Int(day.snowfall.rounded())) cm." }
        if [45, 48].contains(day.code) { return "Nebel: schlechte Sicht." }
        return nil
    }
}
