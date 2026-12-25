import SwiftUI

/// Live-Tempo auf der Tafel: große, leichte, schräge Zahl mit Einheit, rechts das Tageshoch.
struct SpeedReadout: View {
    /// m/s
    let speed: Double?
    /// m/s
    let maxSpeed: Double?

    private var kmh: Int { Int(((speed ?? 0) * 3.6).rounded()) }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Spacing.s) {
            Text("\(kmh)")
                .appText(.speed)
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(kmh)))
                .animation(Motion.quick, value: kmh)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("km/h")
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: Spacing.xxs) {
                Text("Höchsttempo").appText(.eyebrow).foregroundStyle(Theme.textSecondary).lineLimit(1).fixedSize()
                Text(Format.speed(maxSpeed))
                    .appText(.metricSmall)
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, Spacing.s)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.marker))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Geschwindigkeit")
        .accessibilityValue("\(Format.speed(speed)), Höchsttempo \(Format.speed(maxSpeed))")
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        SpeedReadout(speed: 21.7, maxSpeed: 23.4)
    }
        .padding()
        .background(Theme.page)
}
