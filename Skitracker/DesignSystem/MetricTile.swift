import SwiftUI

/// Eine Kennzahl-Kachel (Titel, Wert, optional Symbol und Akzentfarbe).
struct MetricTile: View {
    let title: LocalizedStringKey
    let value: String
    var systemImage: String?
    var tint: Color = Theme.accent
    var prominent = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                if let systemImage { IconBadge(systemImage: systemImage, tint: tint, size: 26) }
                Text(title)
                    .appText(.eyebrow)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(value)
                .appText(prominent ? .display : .metric)
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Spacing.m + 2, radius: Radius.m + 2)
        .accessibilityElement(children: .combine)
    }
}

/// Tacho für die aktuelle Geschwindigkeit: 270°-Bogen mit Neon-Verlauf, Zahl in der Mitte.
struct SpeedGauge: View {
    /// m/s
    let speed: Double?
    /// m/s
    let maxSpeed: Double?
    var scaleMax: Double = 100 / 3.6

    private var kmh: Int { Int(((speed ?? 0) * 3.6).rounded()) }
    private var fraction: Double { min(max((speed ?? 0) / scaleMax, 0), 1) }
    private var maxFraction: Double { min(max((maxSpeed ?? 0) / scaleMax, 0), 1) }

    var body: some View {
        ZStack {
            arc(1).stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(135))
            arc(fraction)
                .stroke(AngularGradient(colors: Theme.speedColors, center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(135))
                .shadow(color: Theme.glowViolet.opacity(0.8), radius: 14)
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: fraction)
            // Markierung Höchstgeschwindigkeit
            if maxFraction > 0 {
                Circle()
                    .fill(Theme.record)
                    .frame(width: 10, height: 10)
                    .shadow(color: Theme.record, radius: 6)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .offset(y: -5)
                    .rotationEffect(.degrees(-135 + 270 * maxFraction))
            }
            VStack(spacing: 0) {
                Text("\(kmh)")
                    .appText(.hero)
                    .foregroundStyle(Theme.iceGradient)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(kmh)))
                    .animation(.snappy, value: kmh)
                Text("km/h").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(9)
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Geschwindigkeit")
        .accessibilityValue(Format.speed(speed))
    }

    private func arc(_ f: Double) -> some Shape {
        Circle().trim(from: 0, to: 0.75 * max(f, 0.0001))
    }
}

#Preview {
    ScrollView {
        VStack(spacing: Spacing.m) {
            SpeedGauge(speed: 15, maxSpeed: 21).frame(width: 260)
            HStack {
                MetricTile(title: "Strecke", value: "12,4 km", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                MetricTile(title: "Höhenmeter ↓", value: "2.310 m", systemImage: "arrow.down.right", tint: Theme.glowPink)
            }
        }
        .padding()
    }
    .appScreen()
    .preferredColorScheme(.dark)
}
