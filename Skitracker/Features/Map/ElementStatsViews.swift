import SwiftUI

/// Kopf des Detailblatts: Name, Farbe der Piste bzw. Lift-Symbol und deine wichtigsten Zahlen.
struct ElementHeroCard: View {
    let selection: MapSelection
    /// nil = wird noch berechnet
    let stats: ElementStats?
    let facts: ElementFacts

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(alignment: .top, spacing: Spacing.m) {
                badge
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(subtitle).appText(.eyebrow).foregroundStyle(.white.opacity(0.8))
                    Text(title)
                        .appText(.title)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            if let stats {
                status(ridden: !stats.rides.isEmpty)
                if stats.rides.isEmpty {
                    HStack(spacing: Spacing.s) { factPills }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(stats.count)×")
                            .font(.system(size: 52, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .accessibilityIdentifier("map.detail.count")
                        Text(stats.dayCount == 1 ? "gefahren an 1 Tag" : "gefahren an \(stats.dayCount) Tagen")
                            .appText(.eyebrow)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    HStack(spacing: Spacing.s) { pills(stats) }
                }
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gradientCard(gradient, padding: Spacing.xl)
        .accessibilityElement(children: .contain)
    }

    /// „Schon gefahren ✓“ bzw. „Noch nicht gefahren“.
    private func status(ridden: Bool) -> some View {
        Label(ridden ? "Schon gefahren" : "Noch nicht gefahren",
              systemImage: ridden ? "checkmark.seal.fill" : "circle.dashed")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(ridden ? Theme.success : .white)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs + 2)
            .background(ridden ? Color.black.opacity(0.35) : Color.white.opacity(0.15), in: Capsule())
            .overlay(Capsule().strokeBorder(ridden ? Theme.success.opacity(0.7) : .white.opacity(0.4), lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ridden ? "Schon gefahren" : "Noch nicht gefahren")
            .accessibilityIdentifier("map.detail.status")
    }

    /// Eckdaten, wenn du noch nie gefahren bist.
    @ViewBuilder
    private var factPills: some View {
        HeroStatPill(value: facts.length > 0 ? Format.distance(facts.length) : "–", title: "Länge", systemImage: "ruler")
        HeroStatPill(value: Format.altitude(facts.drop), title: "Höhenmeter", systemImage: "arrow.up.and.down")
        if isLift {
            HeroStatPill(value: facts.duration.map(Format.duration) ?? "–", title: "Fahrzeit", systemImage: "clock")
        } else {
            HeroStatPill(value: facts.estimatedRunTime.map { "ca. " + Format.duration($0) } ?? "–",
                         title: "Fahrzeit", systemImage: "clock")
        }
    }

    @ViewBuilder
    private func pills(_ stats: ElementStats) -> some View {
        if stats.isLift {
            HeroStatPill(value: stats.averageWait.map(Format.duration) ?? "–", title: "Ø Warten", systemImage: "hourglass")
            HeroStatPill(value: stats.averageRideTime.map(Format.duration) ?? "–", title: "Ø Fahrt", systemImage: "clock")
            HeroStatPill(value: Format.altitude(stats.totalAscent), title: "Hm bergauf", systemImage: "arrow.up.right")
        } else {
            HeroStatPill(value: stats.fastestTime.map { Format.duration($0.duration) } ?? "–",
                         title: "Bestzeit", systemImage: "stopwatch")
            HeroStatPill(value: kmh(stats.topSpeed?.maxSpeed), title: "Max km/h", systemImage: "bolt.fill")
            HeroStatPill(value: facts.length > 0 ? Format.distance(facts.length) : "–", title: "Länge", systemImage: "ruler")
        }
    }

    private func kmh(_ speed: Double?) -> String {
        guard let speed, speed > 0 else { return "–" }
        return (speed * 3.6).formatted(.number.precision(.fractionLength(1)))
    }

    private var isLift: Bool { if case .lift = selection { true } else { false } }

    private var title: String {
        switch selection {
        case .piste(let p): p.title
        case .lift(let l): l.title
        }
    }

    private var subtitle: String {
        switch selection {
        case .piste(let p): "Piste · \(p.difficulty.title)"
        case .lift(let l): l.kind.title
        }
    }

    private var badge: some View {
        Group {
            switch selection {
            case .piste(let p):
                Text(p.ref ?? "–")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(Spacing.xs)
            case .lift:
                Image(systemName: "cablecar.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 52, height: 52)
        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 1))
    }

    private var gradient: LinearGradient {
        switch selection {
        case .piste(let p):
            let c = p.difficulty.mapColor
            return LinearGradient(colors: [c, c.opacity(0.55), Theme.glowViolet.opacity(0.6)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        case .lift:
            return Theme.hotGradient
        }
    }
}

/// Eine Fahrt auf der Piste bzw. mit dem Lift in der Liste „Deine Fahrten“.
struct ElementRideRow: View {
    let ride: ElementStats.Ride
    let isLift: Bool
    /// Schnellste Fahrt (Krone).
    var isBest = false

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(spacing: 0) {
                Text(ride.start.formatted(.dateTime.day()))
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Text(ride.start.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "de_AT"))))
                    .appText(.eyebrow)
            }
            .foregroundStyle(.white)
            .frame(width: 44, height: 46)
            .background(isLift ? Theme.hotGradient : Theme.accentGradient,
                        in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack(spacing: Spacing.xs) {
                    Text(ride.start.formatted(date: .omitted, time: .shortened))
                        .appText(.headline)
                        .foregroundStyle(Theme.textPrimary)
                    if isBest {
                        Image(systemName: "crown.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.goldGradient)
                            .accessibilityLabel("Schnellste Fahrt")
                    }
                }
                HStack(spacing: Spacing.m) {
                    Label(Format.duration(ride.duration), systemImage: "clock")
                    if isLift {
                        if let wait = ride.wait, wait > 0 {
                            Label(Format.duration(wait), systemImage: "hourglass")
                                .foregroundStyle(wait >= WaitTimes.busyThreshold ? Theme.lift : Theme.textSecondary)
                        }
                    } else {
                        Label(Format.speed(ride.maxSpeed), systemImage: "bolt.fill")
                        Label(Format.distance(ride.distance), systemImage: "ruler")
                    }
                }
                .labelStyle(CompactLabelStyle())
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
            }
        }
        .padding(.vertical, Spacing.xxs)
        .accessibilityElement(children: .combine)
    }
}

/// Symbol und Text eng beieinander (Listen ziehen normale Labels auseinander).
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

#Preview {
    let piste = Piste(id: "1", ref: "12", name: "Velill", difficulty: .intermediate, isArea: false,
                      isConnection: false, line: [], length: 1800, minElevation: 1800, maxElevation: 2400)
    ScrollView {
        ElementHeroCard(selection: .piste(piste), stats: ElementStats(key: "piste:12", days: []),
                        facts: ElementFacts(sections: 1, length: 1800, top: 2400, bottom: 1800))
            .padding()
    }
    .appScreen()
    .preferredColorScheme(.dark)
}
