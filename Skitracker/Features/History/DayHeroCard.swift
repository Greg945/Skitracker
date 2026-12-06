import SwiftUI

/// Kopf des Tagesdetails: Datum, Skigebiet und die wichtigsten Zahlen auf einer Leuchtkarte.
struct DayHeroCard: View {
    let day: SkiDayRecord
    let summary: DaySummary
    var resortName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(day.startDate.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_AT"))))
                        .appText(.eyebrow)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(day.startDate.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_AT"))))
                        .appText(.title)
                        .foregroundStyle(.white)
                    if let resortName {
                        Label(resortName, systemImage: "mappin.and.ellipse")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                Spacer()
                Image(systemName: "mountain.2.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .white.opacity(0.5), radius: 10)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.altitude(day.descent))
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("Höhenmeter bergab").appText(.eyebrow).foregroundStyle(.white.opacity(0.8))
            }
            HStack(spacing: Spacing.s) {
                stat("\(summary.runs.count)", "Abfahrten", "figure.skiing.downhill")
                    .accessibilityIdentifier("detail.runCount")
                stat("\(summary.lifts.count)", "Lifte", "cablecar")
                stat(Format.distance(day.distance), "Strecke", "point.topleft.down.to.point.bottomright.curvepath")
                stat(Format.speed(day.maxSpeed).replacingOccurrences(of: " km/h", with: ""), "Max km/h", "bolt.fill")
            }
        }
        .gradientCard(Theme.accentGradient, padding: Spacing.xl)
    }

    private func stat(_ value: String, _ title: LocalizedStringKey, _ icon: String) -> some View {
        HeroStatPill(value: value, title: title, systemImage: icon)
    }
}
