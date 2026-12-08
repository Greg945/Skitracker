import SwiftUI

/// Technik live auf „Heute“: aktueller Aufkantwinkel (Neigungsanzeige) und G-Kraft während der
/// Abfahrt, dazu Tageswerte (max. Winkel, Kurven, Sprünge).
struct LiveTechniqueCard: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let t = environment.tracking.technique
        let current = t.isCurrent()
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                IconBadge(systemImage: "figure.skiing.crosscountry", tint: Theme.glowViolet, size: 26)
                Text("Technik live").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                Spacer()
                if let jump = recentJump(t) {
                    Label("Sprung \(jump.formatted(.number.precision(.fractionLength(1)))) s", systemImage: "arrow.up.forward")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.record)
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, Spacing.xs)
                        .background(Theme.record.opacity(0.16), in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityIdentifier("today.technique.jumpFlash")
                }
            }
            HStack(alignment: .center, spacing: Spacing.l) {
                LeanIndicator(lean: current ? t.currentLean : nil)
                    .frame(width: 120, height: 72)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(leanText(current ? t.currentLean : nil))
                        .appText(.display)
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("today.technique.lean")
                    Text(current ? sideText(t.currentLean) : String(localized: "Misst in der Abfahrt"))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    Text("G-Kraft \(current ? gText(t.currentG) : "–")")
                        .appText(.metricSmall)
                        .foregroundStyle(Theme.glowCyan)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                stat("Max. Winkel", t.hasData ? "\(Int(t.maxLean.rounded()))°" : "–", Theme.record)
                    .accessibilityIdentifier("today.technique.maxLean")
                divider
                stat("Kurven", "\(t.turns)", Theme.run)
                    .accessibilityIdentifier("today.technique.turns")
                divider
                stat("Sprünge", t.jumps == 0 ? "0"
                     : "\(t.jumps) · \(t.longestAirtime.formatted(.number.precision(.fractionLength(1)))) s", Theme.glowPink)
                    .accessibilityIdentifier("today.technique.jumps")
            }
        }
        .card(padding: Spacing.l, radius: Radius.l)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: t)
        .sensoryFeedback(.impact(weight: .medium), trigger: t.jumps)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.technique")
    }

    /// Sprung der letzten 10 s (Sensorzeit) für das Abzeichen.
    private func recentJump(_ t: LiveTechnique) -> Double? {
        guard let jump = t.lastJump, let now = t.lastPoint, now.timeIntervalSince(jump.time) <= 10 else { return nil }
        return jump.airtime
    }

    private func leanText(_ lean: Double?) -> String {
        lean.map { "\(Int(abs($0).rounded()))°" } ?? "–"
    }

    private func sideText(_ lean: Double?) -> String {
        guard let lean else { return String(localized: "geradeaus / zu langsam") }
        if abs(lean) < 3 { return String(localized: "geradeaus") }
        return lean > 0 ? String(localized: "Linkskurve") : String(localized: "Rechtskurve")
    }

    private func gText(_ g: Double?) -> String {
        g.map { $0.formatted(.number.precision(.fractionLength(1))) + " g" } ?? "–"
    }

    private var divider: some View {
        Rectangle().fill(Theme.stroke).frame(width: 1, height: 32)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: Spacing.xs) {
            Text(value)
                .appText(.metricSmall)
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Halbkreis mit Zeiger: so weit kippt der Körper in die Kurve (links = nach links).
private struct LeanIndicator: View {
    /// Grad, positiv = links; nil = keine Messung.
    let lean: Double?

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height - 4)
            let radius = min(size.width / 2, size.height) - 6
            // Skala −60° … +60°
            var arc = Path()
            arc.addArc(center: center, radius: radius, startAngle: .degrees(-150), endAngle: .degrees(-30), clockwise: false)
            ctx.stroke(arc, with: .linearGradient(Gradient(colors: Theme.speedColors.reversed() + Theme.speedColors),
                                                  startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width, y: 0)),
                       style: StrokeStyle(lineWidth: 6, lineCap: .round))
            for mark in stride(from: -60.0, through: 60.0, by: 30) {
                let a = Angle.degrees(-90 - mark).radians
                let p1 = CGPoint(x: center.x + cos(a) * (radius - 10), y: center.y + sin(a) * (radius - 10))
                let p2 = CGPoint(x: center.x + cos(a) * (radius - 16), y: center.y + sin(a) * (radius - 16))
                var tick = Path(); tick.move(to: p1); tick.addLine(to: p2)
                ctx.stroke(tick, with: .color(Theme.textTertiary), lineWidth: 1.5)
            }
            guard let lean else { return }
            let clamped = max(-60, min(60, lean))
            let a = Angle.degrees(-90 - clamped).radians
            var needle = Path()
            needle.move(to: center)
            needle.addLine(to: CGPoint(x: center.x + cos(a) * (radius - 4), y: center.y + sin(a) * (radius - 4)))
            ctx.stroke(needle, with: .color(Theme.textPrimary), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)),
                     with: .color(Theme.textPrimary))
        }
        .animation(.spring(response: 0.3), value: lean)
        .accessibilityLabel("Aufkantwinkel")
        .accessibilityValue(lean.map { "\(Int(abs($0).rounded())) Grad" } ?? "keine Messung")
    }
}

#Preview {
    LiveTechniqueCard()
        .padding()
        .environment(AppEnvironment.preview)
        .preferredColorScheme(.dark)
}
