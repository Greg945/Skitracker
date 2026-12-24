import SwiftUI

/// Führung auf der Piste über der Karte: nächster Schritt groß („in 320 m · Links auf Piste 14“),
/// danach der übernächste, Restweg und Beenden. Vibriert bei jedem neuen Schritt und kurz davor.
struct NavigationBanner: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showSteps = false

    var body: some View {
        let nav = environment.navigation
        if let route = nav.route, let resort = environment.defaultResort {
            let progress = nav.progress
            let index = progress?.stepIndex ?? 0
            let current = route.steps.indices.contains(index) ? route.steps[index] : route.steps.first
            let next = route.steps.indices.contains(index + 1) ? route.steps[index + 1] : nil
            // Rechnet mit jedem neuen Standort neu
            let timetable = RouteTimetable(route: route, along: progress?.along ?? 0, goalKey: nav.goalKey, at: .now, hours: environment.status.hours, status: environment.status.status)
            VStack(alignment: .leading, spacing: 0) {
                if progress?.arrived == true {
                    HStack(spacing: Spacing.m) {
                        Image(systemName: "flag.checkered").font(.title2.weight(.heavy))
                        VStack(alignment: .leading) {
                            Text(nav.isTour ? "Runde geschafft!" : "Angekommen!").appText(.title)
                            Text(route.goalTitle).font(.subheadline.weight(.bold))
                        }
                        Spacer()
                        closeButton
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(Spacing.m)
                } else if let step = progress == nil ? current : (next ?? current) {
                    HStack(alignment: .center, spacing: Spacing.m) {
                        Image(systemName: step.symbol)
                            .font(.system(size: 28, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 56, height: 56)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.marker)
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.outline, lineWidth: 2)))
                        VStack(alignment: .leading, spacing: 2) {
                            if progress == nil {
                                Text("Los geht's").font(.caption.weight(.bold)).foregroundStyle(Theme.marker)
                            } else if let toNext = progress?.toNext, next != nil {
                                BigNumber(formatted: Format.distance(toNext), style: .metric, color: .white)
                            } else {
                                Text("Bis zum Ziel").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                            }
                            HStack(spacing: Spacing.xs) {
                                Text(step.instruction).font(.subheadline.weight(.semibold))
                                if case .piste(let d) = step.kind { PisteDot(color: d.mapColor, size: 10) }
                                Text(step.title).font(.subheadline.weight(.heavy)).lineLimit(1)
                            }
                            .foregroundStyle(.white)
                        }
                        Spacer(minLength: 0)
                        closeButton
                    }
                    .padding(Spacing.m)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("nav.banner")
                    if !nav.blocked.isEmpty {
                        Label("\(nav.blocked.joined(separator: ", ")) zu, kein anderer Weg gefunden", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.bold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s)
                            .background(Theme.marker)
                            .accessibilityIdentifier("nav.blocked")
                    }
                    if nav.blocked.isEmpty, let text = timetable?.riskText {
                        Label(text, systemImage: "clock.badge.exclamationmark.fill")
                            .font(.footnote.weight(.bold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s)
                            .background(Theme.marker)
                            .accessibilityIdentifier("nav.closing")
                    }
                    Button {
                        withAnimation(Motion.enter) { showSteps.toggle() }
                    } label: {
                        HStack {
                            Text(nav.isTour ? "Noch \(Format.distance(progress?.remaining ?? route.distance)) · Runde: \(route.goalTitle)"
                                 : "Noch \(Format.distance(progress?.remaining ?? route.distance)) bis \(route.goalTitle)")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                            Spacer()
                            if let timetable {
                                Text("an ca. \(RouteTimetable.clock(timetable.arrival))").font(.caption.weight(.heavy)).monospacedDigit().layoutPriority(1)
                            }
                            Image(systemName: showSteps ? "chevron.up" : "list.bullet").font(.caption.weight(.bold))
                        }
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, Spacing.m)
                        .frame(height: 34)
                        .background(Theme.cobalt)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nav.steps")
                    if showSteps {
                        VStack(spacing: 0) {
                            ForEach(route.steps) { s in
                                RouteStepRow(step: s, resort: resort, highlighted: s.index == index)
                                    .padding(.horizontal, Spacing.m)
                            }
                        }
                        .background(Color.white)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).fill(Theme.ink))
            .clipShape(RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).strokeBorder(Theme.outline, lineWidth: Sticker.border))
            .background(RoundedRectangle(cornerRadius: Radius.l, style: .continuous).fill(Theme.hardShadow).offset(x: 4, y: 4))
            .sensoryFeedback(.impact(weight: .heavy), trigger: nav.cue)
            .sensoryFeedback(.warning, trigger: nav.reroutes)
        }
    }

    private var closeButton: some View {
        Button {
            withAnimation(Motion.enter) { environment.navigation.stop() }
        } label: {
            Image(systemName: "xmark")
        }
        .buttonStyle(RoundIconButtonStyle(size: 36))
        .accessibilityLabel("Navigation beenden")
        .accessibilityIdentifier("nav.stop")
    }
}
