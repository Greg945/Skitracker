import SwiftUI

/// Kopf des Tagesdetails: Datum, Skigebiet, die Höhenmeter groß und darunter der Tag als
/// Bergsilhouette (Lift hoch rosa, Piste runter blau). Kennzahlen auf weißer Fläche darunter.
struct DayHeroCard: View {
    let day: SkiDayRecord
    let summary: DaySummary
    var resortName: String?
    var relief: [DayRelief.Sample] = []

    private var locale: Locale { Locale(identifier: "de_AT") }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(day.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Text(Format.altitude(day.descent))
                    .appText(.hero)
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(resortName.map { String(localized: "bergab in \($0)") } ?? String(localized: "bergab"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            if relief.count > 1 {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    DayRelief(samples: relief, lineWidth: 2.5)
                        .frame(height: 112)
                    HStack {
                        Text(day.startDate.formatted(date: .omitted, time: .shortened))
                        Spacer()
                        legend(Theme.lift, "Lift")
                        legend(Theme.run, "Piste")
                        Spacer()
                        Text((day.endDate ?? day.startDate).formatted(date: .omitted, time: .shortened))
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Höhenrelief des Tages")
            }
            HStack(spacing: Spacing.m) {
                FigureLabel(value: "\(summary.runs.count)", title: "Abfahrten")
                    .accessibilityIdentifier("detail.runCount")
                FigureLabel(value: "\(summary.lifts.count)", title: "Lifte")
                FigureLabel(value: Format.distance(day.distance), title: "Strecke")
                FigureLabel(value: Format.speed(day.maxSpeed), title: "Max", valueColor: Theme.record)
            }
            .insetPanel(padding: Spacing.m)
        }
        .card(padding: Spacing.l, radius: Radius.xl)
    }

    private func legend(_ color: Color, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: Spacing.xs) {
            Capsule().fill(color).frame(width: 12, height: 3)
            Text(title)
        }
    }
}
