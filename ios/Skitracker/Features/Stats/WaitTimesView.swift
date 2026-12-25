import Charts
import SwiftUI

/// Wartezeiten aus den eigenen Skitagen: je Uhrzeit und je Lift.
struct WaitTimesView: View {
    let waits: WaitTimes
    let resort: Resort

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 0) {
                    BigNumber(formatted: Format.duration(waits.total / Double(max(waits.liftRides, 1))), style: .hero)
                    Text("Anstehen im Schnitt pro Fahrt").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                TileGrid(columns: 2) {
                    StatTile(title: "Insgesamt", value: Format.hoursMinutes(waits.total))
                    StatTile(title: "Liftfahrten", value: "\(waits.liftRides)")
                }
            }
            .card()
            if !waits.byHour.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Nach Uhrzeit").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    HourChart(byHour: waits.byHour).frame(height: 180).accessibilityIdentifier("waits.chart")
                    let quiet = waits.quietestHours()
                    if waits.byHour.count >= 2, !quiet.isEmpty {
                        Label("Am ruhigsten: \(quiet.map { "\($0)–\($0 + 1) Uhr" }.joined(separator: ", "))", systemImage: "clock")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    }
                }
                .card()
            }
            if !waits.lifts.isEmpty {
                Text("Je Lift, im Schnitt").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                ForEach(waits.lifts) { lift in
                    NavigationLink {
                        LiftWaitDetail(stats: lift, title: resort.title(forGroup: lift.key))
                    } label: {
                        HStack(spacing: Spacing.m) {
                            IconBadge(systemImage: "cablecar", tint: Theme.lift, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resort.title(forGroup: lift.key)).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                                Text(lift.count == 1 ? "1 Fahrt" : "\(lift.count) Fahrten · längste \(Format.duration(lift.longest))")
                                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Text(Format.duration(lift.average)).font(.headline.weight(.heavy))
                                .foregroundStyle(lift.average >= WaitTimes.busyThreshold ? Theme.queue : Theme.textPrimary)
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                        }
                        .monospacedDigit()
                        .card(padding: Spacing.m, radius: Radius.m)
                    }
                    .buttonStyle(.pressable)
                }
            }
            Text("Aus deinen eigenen Skitagen: Anstehen vor dem Lift, erkannt am Stillstand an der Talstation. Bleibt ein Lift unterwegs stehen, zählt das nicht. Live-Wartezeiten gibt es für Ischgl nicht öffentlich.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        .background { AppBackground() }
        .navigationTitle("Wartezeiten")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LiftWaitDetail: View {
    let stats: WaitTimes.LiftStats
    let title: String

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 0) {
                    BigNumber(formatted: Format.duration(stats.average), style: .hero)
                    Text("Anstehen im Schnitt").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                TileGrid(columns: 3) {
                    StatTile(title: "Median", value: Format.duration(stats.median))
                    StatTile(title: "Längste", value: Format.duration(stats.longest))
                    StatTile(title: "Fahrten", value: "\(stats.count)")
                }
            }
            .card()
            if stats.byHour.count >= 2 {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Nach Uhrzeit").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                    HourChart(byHour: stats.byHour).frame(height: 160)
                }
                .card()
            }
            FoldCard("Alle Fahrten", summary: "\(stats.count)") {
                ForEach(stats.samples.reversed(), id: \.date) { s in
                    HStack {
                        Text(s.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(s.wait > 0 ? Format.duration(s.wait) : String(localized: "direkt")).fontWeight(.bold).foregroundStyle(Theme.textPrimary)
                    }
                    .font(.subheadline).monospacedDigit()
                }
            }
        }
        .background { AppBackground() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HourChart: View {
    let byHour: [Int: TimeInterval]

    var body: some View {
        Chart(byHour.sorted { $0.key < $1.key }, id: \.key) { hour, wait in
            BarMark(x: .value("Uhrzeit", "\(hour)"), y: .value("Minuten", wait / 60))
                .foregroundStyle(wait >= WaitTimes.busyThreshold ? Theme.queue : Theme.cobalt)
                .cornerRadius(4)
        }
        .chartYAxisLabel("min")
        .chartXAxisLabel("Uhr")
    }
}
