import SwiftUI

/// Kopf des Detailblatts: Nummer in Pistenfarbe bzw. Lift-Symbol, Name, ob schon gefahren, und deine
/// wichtigsten Zahlen (oder die Eckdaten, solange du sie noch nicht gefahren bist).
struct ElementHeroCard: View {
    let selection: MapSelection
    /// nil = wird noch berechnet
    let stats: ElementStats?
    let facts: ElementFacts
    /// Sonnenzeiten heute; nil bei Liften oder solange gerechnet wird.
    var sunDay: SunDay?
    /// Schnitt von dir und deiner Crew; nil = noch keine Bewertung.
    var rating: CrewRatings.Summary?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(alignment: .center, spacing: Spacing.m) {
                badge
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary) }
                    Text(title)
                        .appText(.title)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let rating {
                HStack(spacing: Spacing.s) {
                    StarsView(value: rating.average)
                    Text("\(RatingText.average(rating.average)) · \(RatingText.count(rating.count))")
                        .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("map.detail.stars")
            }
            if let sunDay {
                Label(SunText.windows(sunDay), systemImage: sunDay.windows.isEmpty ? "cloud.sun" : "sun.max.fill")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, Spacing.s)
                    .background(sunDay.windows.isEmpty ? Theme.field : Theme.marker, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("map.detail.sun")
            }
            if let stats {
                if stats.rides.isEmpty {
                    status
                    HStack(spacing: Spacing.m) { factFigures }
                        .insetPanel(padding: Spacing.m)
                } else {
                    HStack(spacing: Spacing.s) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                        Text("\(stats.count)× gefahren").foregroundStyle(Theme.textPrimary)
                            .accessibilityIdentifier("map.detail.count")
                        Text(stats.dayCount == 1 ? "an 1 Tag" : "an \(stats.dayCount) Tagen").foregroundStyle(Theme.textSecondary)
                    }
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    HStack(spacing: Spacing.m) { figures(stats) }
                        .insetPanel(padding: Spacing.m)
                }
            } else {
                ProgressView().tint(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Spacing.l, radius: Radius.xl)
        .accessibilityElement(children: .contain)
    }

    private var status: some View {
        Label("Noch nicht gefahren", systemImage: "circle.dashed")
            .labelStyle(CompactLabelStyle())
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("map.detail.status")
    }

    /// Eckdaten, wenn du noch nie gefahren bist.
    @ViewBuilder
    private var factFigures: some View {
        FigureLabel(value: facts.length > 0 ? Format.distance(facts.length) : "–", title: "Länge")
        FigureLabel(value: Format.altitude(facts.drop), title: "Höhenmeter")
        if isLift {
            FigureLabel(value: facts.duration.map(Format.duration) ?? "–", title: "Fahrzeit")
        } else {
            FigureLabel(value: facts.estimatedRunTime.map { "ca. " + Format.hoursMinutes(max($0, 60)) } ?? "–", title: "Fahrzeit")
        }
    }

    @ViewBuilder
    private func figures(_ stats: ElementStats) -> some View {
        if stats.isLift {
            FigureLabel(value: stats.averageWait.map(Format.duration) ?? "–", title: "Ø Warten")
            FigureLabel(value: stats.averageRideTime.map(Format.duration) ?? "–", title: "Ø Fahrt")
            FigureLabel(value: Format.altitude(stats.totalAscent), title: "Bergauf")
        } else {
            FigureLabel(value: stats.fastestTime.map { Format.duration($0.duration) } ?? "–", title: "Bestzeit")
            FigureLabel(value: Format.speed(stats.topSpeed?.maxSpeed), title: "Max", valueColor: Theme.record)
            FigureLabel(value: facts.length > 0 ? Format.distance(facts.length) : "–", title: "Länge")
        }
    }

    private var isLift: Bool { if case .lift = selection { true } else { false } }

    private var title: String {
        switch selection {
        // Die Nummer steht schon links im Kreis
        case .piste(let p): Self.name(p) ?? p.difficulty.title.prefix(1).uppercased() + p.difficulty.title.dropFirst()
        case .lift(let l): l.title
        }
    }

    /// Eigener Name der Piste, falls sie einen hat.
    private static func name(_ p: Piste) -> String? { p.name.flatMap { $0 == p.ref || $0.isEmpty ? nil : $0 } }

    /// Ohne Namen steht die Schwierigkeit schon im Titel.
    private var subtitle: String? {
        switch selection {
        case .piste(let p) where Self.name(p) == nil: p.isConnection ? String(localized: "Verbindung") : nil
        case .piste(let p): p.isConnection ? String(localized: "Verbindung · \(p.difficulty.title)") : "Piste · \(p.difficulty.title)"
        case .lift(let l): l.kind.title
        }
    }

    private var badge: some View {
        Group {
            switch selection {
            case .piste(let p):
                Text(p.ref ?? "–")
                    .font(.system(.title3, weight: .heavy).width(.expanded))
                    .foregroundStyle(Theme.onFill(p.difficulty.mapColor))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(Spacing.xs)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(p.difficulty.mapColor).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)))
            case .lift:
                Image(systemName: "cablecar")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.marker)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Theme.ink))
            }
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
                    .font(.system(.title3, weight: .heavy).width(.expanded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(ride.start.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "de_AT"))))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack(spacing: Spacing.xs) {
                    Text(ride.start.formatted(date: .omitted, time: .shortened))
                        .appText(.headline)
                        .foregroundStyle(Theme.textPrimary)
                    if isBest {
                        Image(systemName: "crown.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.record)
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

}
