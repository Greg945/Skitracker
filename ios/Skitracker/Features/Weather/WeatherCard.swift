import SwiftUI

/// Wettersymbol in Farben, die auf Weiß lesbar sind (die mehrfarbigen Symbole von Apple haben weiße Wolken).
struct WeatherIcon: View {
    let code: Int

    var body: some View {
        Image(systemName: WeatherCode.symbol(code))
            .symbolRenderingMode(.palette)
            .foregroundStyle(primary, secondary)
            .accessibilityLabel(WeatherCode.title(code))
    }

    private var primary: Color { code <= 1 ? Theme.sun : Theme.queue }
    private var secondary: Color { code <= 3 ? Theme.sun : Theme.cobalt }
}

/// Wetter kurz auf „Heute“: nur der Berg, und was sich in den nächsten Stunden ändert.
struct WeatherStrip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.weather
        Group {
            if let w = service.weather {
                let c = w.summit.current
                let hint = MountainOutlook.hint(w.summit.nextHours(from: .now), elevation: w.summit.elevation, format: SunText.dayTime)
                    ?? w.summit.upcomingDays(from: .now).first.flatMap(WeatherCode.hint)
                HStack(alignment: .center, spacing: Spacing.m) {
                    WeatherIcon(code: c.code).font(.title2).frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int(c.temperature.rounded()))° am Berg · Wind \(Int(c.wind.rounded())) km/h")
                            .font(.headline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text(hint ?? WeatherCode.title(c.code))
                            .font(.subheadline).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(service.errorMessage ?? String(localized: "Wetter wird geladen …"))
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, Spacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.weather")
        .task { await service.refresh() }
    }
}

/// Wetter am Skigebiet: jetzt, die nächsten Stunden am Berg und zehn Tage zum Wischen.
struct WeatherCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.weather
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let w = service.weather {
                HStack(alignment: .top, spacing: Spacing.m) {
                    now(w.summit)
                    now(w.valley)
                }
                let hours = w.summit.nextHours(from: .now)
                if let hint = MountainOutlook.hint(hours, elevation: w.summit.elevation, format: SunText.dayTime)
                    ?? w.summit.upcomingDays(from: .now).first.flatMap(WeatherCode.hint) {
                    Banner(text: hint, systemImage: "exclamationmark.triangle")
                }
                if let first = hours.first, hours.count > 2 {   // am Abend bliebe eine einzelne Stunde übrig
                    if !SunService.calendar.isDateInToday(first.time) {
                        Text("Morgen am Berg").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    }
                    HourStrip(hours: hours)
                }
                facts(hours)
                Divider().overlay(Theme.stroke)
                let days = w.summit.upcomingDays(from: .now)
                if !days.isEmpty {
                    let trend = w.fetched.addingTimeInterval(Double(OpenMeteo.trendFrom - 1) * 86_400)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.l) {
                            ForEach(days) { d in day(d).opacity(d.date >= trend ? 0.6 : 1) }
                        }
                    }
                    .accessibilityIdentifier("weather.days")
                    Text("Zum Wischen. Blasse Tage sind nur ein grober Trend.")
                        .font(.caption2).foregroundStyle(Theme.textTertiary)
                }
                Text("\(StatusText.asOf(w.fetched)) · \(OpenMeteo.shortAttribution)")
                    .font(.caption2).foregroundStyle(Theme.textTertiary)
            } else {
                Text(service.errorMessage ?? String(localized: "Wetter wird geladen …"))
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mountain.weather")
        .task { await service.refresh() }
    }

    private func now(_ p: ResortWeather.Place) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("\(p.name) · \(Format.altitude(p.elevation))")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(alignment: .center, spacing: Spacing.s) {
                Text("\(Int(p.current.temperature.rounded()))°").appText(.metric).monospacedDigit().foregroundStyle(Theme.textPrimary)
                WeatherIcon(code: p.current.code).font(.title2)
            }
            Text("Wind \(Int(p.current.wind.rounded())), Böen \(Int(p.current.gusts.rounded())) km/h")
                .font(.caption).monospacedDigit().foregroundStyle(Theme.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Sicht, Nullgradgrenze und Neuschnee der nächsten Stunden, wenn bekannt.
    @ViewBuilder
    private func facts(_ hours: [ResortWeather.Hour]) -> some View {
        let sight = hours.compactMap(\.visibility).min(), freezing = hours.first?.freezingLevel
        if sight != nil || freezing != nil {
            HStack(alignment: .top, spacing: Spacing.m) {
                if let sight {
                    FigureLabel(value: sight >= 10_000 ? "> 10 km" : Format.distance(sight), title: "Sicht mind.")
                }
                if let freezing { FigureLabel(value: Format.altitude((freezing / 100).rounded() * 100), title: "Nullgrad") }
                FigureLabel(value: "\(hours.reduce(0) { $0 + $1.snowfall }.formatted(.number.precision(.fractionLength(0...1)))) cm", title: "Neuschnee")
            }
        }
    }

    private func day(_ d: ResortWeather.Day) -> some View {
        VStack(spacing: Spacing.xs) {
            Text(dayName(d.date))
                .font(.caption.weight(.bold)).foregroundStyle(Theme.textPrimary)
            WeatherIcon(code: d.code).frame(height: 20)   // Symbole sind verschieden hoch, die Zeilen darunter sollen fluchten
            Text("\(Int(d.minTemperature.rounded()))° / \(Int(d.maxTemperature.rounded()))°").font(.caption).monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Label(d.snowfall >= 0.5 ? "\(Int(d.snowfall.rounded())) cm" : "\(Int(d.sunshine.rounded())) h",
                  systemImage: d.snowfall >= 0.5 ? "snowflake" : "sun.max")
                .labelStyle(.titleAndIcon)
                .font(.caption2).foregroundStyle(Theme.textSecondary)
        }
        .frame(minWidth: 64)
        .accessibilityElement(children: .combine)
    }

    /// „Heute“, sonst Wochentag und Datum: Bei zehn Tagen kommt jeder Wochentag zweimal vor.
    private func dayName(_ date: Date) -> String {
        if SunService.calendar.isDateInToday(date) { return String(localized: "Heute") }
        let weekday = date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "de_AT")))
        return "\(weekday) \(SunService.calendar.component(.day, from: date))."
    }
}

/// Stunden am Berg nebeneinander: Uhrzeit, Symbol, Temperatur, Böen.
private struct HourStrip: View {
    let hours: [ResortWeather.Hour]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.l) {
                ForEach(hours) { h in
                    VStack(spacing: Spacing.xs) {
                        Text(h.time.formatted(hourFormat)).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                        WeatherIcon(code: h.code).frame(height: 20)
                        Text("\(Int(h.temperature.rounded()))°").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                        Label("\(Int(h.gusts.rounded()))", systemImage: "wind")
                            .labelStyle(CompactLabelStyle())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(h.gusts >= MountainOutlook.strongGusts ? Theme.danger : Theme.textTertiary)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(h.time.formatted(hourFormat)) Uhr, \(Int(h.temperature.rounded())) Grad, \(WeatherCode.title(h.code)), Böen \(Int(h.gusts.rounded())) Kilometer pro Stunde")
                }
            }
        }
    }

    private var hourFormat: Date.FormatStyle {
        var f = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).locale(Locale(identifier: "de_AT"))
        f.timeZone = SunService.timeZone
        return f
    }
}

#Preview {
    ScrollView { WeatherCard().padding() }
        .environment(AppEnvironment.preview)
}
