import SwiftUI

/// Eine Kennzahl-Kachel (Titel, Wert, optional Symbol).
struct MetricTile: View {
    let title: LocalizedStringKey
    let value: String
    var systemImage: String?
    var prominent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage ?? "")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(prominent ? .system(size: 44, weight: .bold, design: .rounded) : .title3.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack {
        MetricTile(title: "Geschwindigkeit", value: "54,3 km/h", systemImage: "speedometer", prominent: true)
        HStack {
            MetricTile(title: "Strecke", value: "12,4 km", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            MetricTile(title: "Höhenmeter ↓", value: "2.310 m", systemImage: "arrow.down.right")
        }
    }
    .padding()
}
