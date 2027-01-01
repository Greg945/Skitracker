import Foundation

/// Feste Beispiel-Antwort von Open-Meteo (Ischgl, Tal und Berg) für UI-Tests und Unit-Tests:
/// Start mit `-weatherSample` zeigt sie statt echter Daten.
nonisolated enum WeatherSample {
    static let json = #"""
[{"latitude":46.99769,"longitude":10.263752,"utc_offset_seconds":3600,"timezone":"Europe/Vienna","timezone_abbreviation":"GMT+1","elevation":1377.0,"current_units":{"time":"iso8601","interval":"seconds","temperature_2m":"\u00b0C","weather_code":"wmo code","wind_speed_10m":"km/h","wind_gusts_10m":"km/h"},"current":{"time":"2026-12-06T10:15","interval":900,"temperature_2m":3.3,"weather_code":0,"wind_speed_10m":2.9,"wind_gusts_10m":4.7},"daily_units":{"time":"iso8601","weather_code":"wmo code","temperature_2m_max":"\u00b0C","temperature_2m_min":"\u00b0C","snowfall_sum":"cm","sunshine_duration":"s","wind_gusts_10m_max":"km/h"},"daily":{"time":["2026-12-06","2026-12-07","2026-12-08"],"weather_code":[2,3,3],"temperature_2m_max":[5.5,3.5,3.9],"temperature_2m_min":[1.5,-0.5,-8.7],"snowfall_sum":[0.0,0.0,0.0],"sunshine_duration":[28898.24,28800.0,26358.1],"wind_gusts_10m_max":[7.9,9.4,21.2]}},{"latitude":46.94763,"longitude":10.251681,"utc_offset_seconds":3600,"timezone":"Europe/Vienna","timezone_abbreviation":"GMT+1","elevation":2864.0,"location_id":1,"current_units":{"time":"iso8601","interval":"seconds","temperature_2m":"\u00b0C","weather_code":"wmo code","wind_speed_10m":"km/h","wind_gusts_10m":"km/h"},"current":{"time":"2026-12-06T10:15","interval":900,"temperature_2m":-5.6,"weather_code":71,"wind_speed_10m":3.1,"wind_gusts_10m":20.5},"daily_units":{"time":"iso8601","weather_code":"wmo code","temperature_2m_max":"\u00b0C","temperature_2m_min":"\u00b0C","snowfall_sum":"cm","sunshine_duration":"s","wind_gusts_10m_max":"km/h"},"daily":{"time":["2026-12-06","2026-12-07","2026-12-08"],"weather_code":[2,73,3],"temperature_2m_max":[-2.8,-4.7,-5.1],"temperature_2m_min":[-7.6,-9.9,-9.5],"snowfall_sum":[0.0,12.6,3.1],"sunshine_duration":[29303.26,29001.58,26809.14],"wind_gusts_10m_max":[22.0,20.6,30.2]}}]
"""#

    /// Die Beispiel-Tage ab heute, aneinandergereiht bis zur vollen Vorhersage.
    static func days(_ sample: [ResortWeather.Day], from now: Date = .now) -> [ResortWeather.Day] {
        guard !sample.isEmpty else { return [] }
        let start = Calendar.current.startOfDay(for: now)
        return (0..<OpenMeteo.forecastDays).map { i in
            var d = sample[i % sample.count]
            d.date = Calendar.current.date(byAdding: .day, value: i, to: start) ?? start
            return d
        }
    }

    /// Beispiel-Stunden für heute und morgen: am Vormittag Schneefall, nachmittags klar mit Wind.
    static func hours(from now: Date = .now) -> [ResortWeather.Hour] {
        let start = Calendar.current.startOfDay(for: now)
        return (0..<48).map { i in
            let h = i % 24
            return .init(time: start.addingTimeInterval(Double(i) * 3600), temperature: -9 + Double(min(h, 26 - h)) / 3,
                         code: h < 11 ? 73 : h < 14 ? 2 : 0, gusts: h < 13 ? 22 : 38, snowfall: h < 11 ? 0.7 : 0,
                         visibility: h < 11 ? 1_400 : 24_000, freezingLevel: 1_450)
        }
    }
}
