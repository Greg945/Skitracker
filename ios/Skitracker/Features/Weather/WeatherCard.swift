import SwiftUI

/// Wetter kurz auf der Tafel von „Heute“: Tal und Berg nebeneinander.
struct WeatherStrip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.weather
        Group {
            if let w = service.weather {
                HStack(spacing: Spacing.m) {
                    place(w.valley)
                    Rectangle().fill(Theme.stroke).frame(width: 1, height: 40)
                    place(w.summit)
                }
            } else if let error = service.errorMessage {
                Text(error).font(.footnote).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Wetter wird geladen …").font(.footnote).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .insetPanel(padding: Spacing.m)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.weather")
        .task { await service.refresh() }
    }

    private func place(_ p: ResortWeather.Place) -> some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: WeatherCode.symbol(p.current.code))
                .symbolRenderingMode(.multicolor)
                .font(.title3)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Int(p.current.temperature.rounded()))° · \(p.name)")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(WeatherCode.title(p.current.code)) · Wind \(Int(p.current.wind.rounded())) km/h")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Wetter am Skigebiet ausführlich: jetzt im Tal und am Berg, dazu drei Tage am Berg.
struct WeatherCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.weather
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack {
                SectionTitle(title: "Wetter")
                if service.loading { ProgressView().controlSize(.small).tint(Theme.accent) }
            }
            if let w = service.weather {
                HStack(alignment: .top, spacing: Spacing.m) {
                    now(w.valley)
                    Rectangle().fill(Theme.stroke).frame(width: 1)
                    now(w.summit)
                }
                HStack(spacing: Spacing.s) {
                    ForEach(w.summit.days) { day($0) }
                }
                if let hint = w.summit.days.first.flatMap(WeatherCode.hint) {
                    Banner(text: hint, systemImage: "exclamationmark.triangle")
                }
                Text("Stand \(w.fetched.formatted(date: .omitted, time: .shortened)) · \(OpenMeteo.attribution)")
                    .font(.caption2).foregroundStyle(Theme.textTertiary)
            } else if let error = service.errorMessage {
                Text(error).font(.footnote).foregroundStyle(Theme.textSecondary)
            } else {
                Text("Wird geladen …").font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .card(radius: Radius.xl)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mountain.weather")
        .task { await service.refresh() }
    }

    private func now(_ p: ResortWeather.Place) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("\(p.name) · \(Format.altitude(p.elevation))")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text("\(Int(p.current.temperature.rounded()))°")
                    .appText(.hero)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Image(systemName: WeatherCode.symbol(p.current.code))
                    .symbolRenderingMode(.multicolor)
                    .font(.title2)
            }
            Text("\(WeatherCode.title(p.current.code)) · Wind \(Int(p.current.wind.rounded())) km/h")
                .font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func day(_ d: ResortWeather.Day) -> some View {
        VStack(spacing: Spacing.xs) {
            Text(d.date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "de_AT"))))
                .font(.caption.weight(.medium)).foregroundStyle(Theme.textPrimary)
            Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor)
            Text("\(temp(d.minTemperature)) / \(temp(d.maxTemperature))").font(.caption2).monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Label(d.snowfall >= 0.5 ? "\(Int(d.snowfall.rounded())) cm" : "\(Int(d.sunshine.rounded())) h",
                  systemImage: d.snowfall >= 0.5 ? "snowflake" : "sun.max")
                .labelStyle(.titleAndIcon)
                .font(.caption2).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }

    private func temp(_ t: Double) -> String { "\(Int(t.rounded()))°" }
}
