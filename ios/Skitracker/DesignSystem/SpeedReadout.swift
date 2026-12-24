import SwiftUI

/// Live-Tempo auf der Tafel: große, leichte, schräge Zahl mit Einheit, rechts das Tageshoch.
struct SpeedReadout: View {
    /// m/s
    let speed: Double?
    /// m/s
    let maxSpeed: Double?
    /// Im Lift und in der Pause: eine Zeile, denn dort zählt die letzte Abfahrt mehr als das Tempo.
    var compact = false

    private var kmh: Int { Int(((speed ?? 0) * 3.6).rounded()) }

    var body: some View {
        // Einzeilig kommt die Beschriftung neben das Höchsttempo statt darüber.
        let peak = compact ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
            : AnyLayout(VStackLayout(alignment: .trailing, spacing: Spacing.xxs))
        HStack(alignment: .lastTextBaseline, spacing: Spacing.s) {
            Text("\(kmh)")
                .appText(compact ? .metric : .speed)
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(kmh)))
                .animation(Motion.quick, value: kmh)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("km/h")
                .font((compact ? Font.subheadline : .title3).weight(.bold))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
            peak {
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
        SpeedReadout(speed: 5, maxSpeed: 23.4, compact: true)
    }
        .padding()
        .background(Theme.page)
}
