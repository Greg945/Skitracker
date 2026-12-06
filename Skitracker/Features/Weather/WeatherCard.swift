import SwiftUI

/// Wetter am Skigebiet: jetzt im Tal und am Berg, dazu drei Tage am Berg.
struct WeatherCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.weather
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "Wetter am Berg", systemImage: "snowflake")
                if service.loading { ProgressView().controlSize(.small).tint(Theme.accent) }
            }
            if let w = service.weather {
                HStack(spacing: 12) {
                    now(w.valley)
                    Rectangle().fill(Theme.stroke).frame(width: 1)
                    now(w.summit)
                }
                HStack(spacing: 8) {
                    ForEach(w.summit.days) { day($0) }
                }
                if let hint = w.summit.days.first.flatMap(WeatherCode.hint) {
                    Label(hint, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.warning)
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
        .accessibilityIdentifier("today.weather")
        .task { await service.refresh() }
    }

    private func now(_ p: ResortWeather.Place) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(p.name) · \(Format.altitude(p.elevation))").appText(.eyebrow.original).foregroundStyle(Theme.textSecondary)
            HStack(spacing: 8) {
                Image(systemName: WeatherCode.symbol(p.current.code))
                    .symbolRenderingMode(.multicolor).font(.title)
                Text(temp(p.current.temperature)).appText(.display).monospacedDigit()
                    .foregroundStyle(Theme.iceGradient)
            }
            Text("\(WeatherCode.title(p.current.code)) · Wind \(Int(p.current.wind.rounded())) km/h")
                .font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func day(_ d: ResortWeather.Day) -> some View {
        VStack(spacing: 4) {
            Text(d.date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "de_AT"))))
                .appText(.eyebrow).foregroundStyle(Theme.textPrimary)
            Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor)
            Text("\(temp(d.minTemperature)) / \(temp(d.maxTemperature))").font(.caption2).monospacedDigit()
            Text(d.snowfall >= 0.5 ? "❄︎ \(Int(d.snowfall.rounded())) cm" : "☀︎ \(Int(d.sunshine.rounded())) h")
                .font(.caption2).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
    }

    private func temp(_ t: Double) -> String { "\(Int(t.rounded()))°" }
}
