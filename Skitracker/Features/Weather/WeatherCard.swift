import SwiftUI

/// Wetter am Skigebiet: jetzt im Tal und am Berg, dazu drei Tage am Berg.
struct WeatherCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.weather
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Wetter", systemImage: "mountain.2").font(.headline)
                Spacer()
                if service.loading { ProgressView().controlSize(.small) }
            }
            if let w = service.weather {
                HStack(spacing: 12) {
                    now(w.valley)
                    Divider()
                    now(w.summit)
                }
                HStack(spacing: 8) {
                    ForEach(w.summit.days) { day($0) }
                }
                if let hint = w.summit.days.first.flatMap(WeatherCode.hint) {
                    Label(hint, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                }
                Text("Stand \(w.fetched.formatted(date: .omitted, time: .shortened)) · \(OpenMeteo.attribution)")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if let error = service.errorMessage {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Wird geladen …").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.weather")
        .task { await service.refresh() }
    }

    private func now(_ p: ResortWeather.Place) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(p.name) · \(Format.altitude(p.elevation))").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Image(systemName: WeatherCode.symbol(p.current.code))
                    .symbolRenderingMode(.multicolor).font(.title2)
                Text(temp(p.current.temperature)).font(.title2.weight(.semibold)).monospacedDigit()
            }
            Text("\(WeatherCode.title(p.current.code)) · Wind \(Int(p.current.wind.rounded())) km/h")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func day(_ d: ResortWeather.Day) -> some View {
        VStack(spacing: 4) {
            Text(d.date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "de_AT"))))
                .font(.caption.weight(.semibold))
            Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor)
            Text("\(temp(d.minTemperature)) / \(temp(d.maxTemperature))").font(.caption2).monospacedDigit()
            Text(d.snowfall >= 0.5 ? "❄︎ \(Int(d.snowfall.rounded())) cm" : "☀︎ \(Int(d.sunshine.rounded())) h")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func temp(_ t: Double) -> String { "\(Int(t.rounded()))°" }
}
