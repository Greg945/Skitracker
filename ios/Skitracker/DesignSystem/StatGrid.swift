import SwiftUI

/// Eine kleine Kennzahl im Raster: Titel oben, Wert darunter, optional eine Zusatzzeile.
/// Für gruppierte Werte statt langer `LabeledContent`-Listen.
struct StatCell: View {
    let title: LocalizedStringKey
    let value: String
    var detail: String?
    var systemImage: String?
    var tint: Color = Theme.textTertiary
    /// Wert in der Akzentfarbe hervorheben (z. B. Rekorde in Gold).
    var highlight: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.xs) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            BigNumber(formatted: value, style: .metricSmall, color: highlight ?? Theme.textPrimary)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s + 2)
        .background(Theme.gradient(highlight == nil ? Theme.field : Theme.markerSoft), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .overlay {
            if highlight != nil {
                RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Raster aus `StatCell`s (standardmäßig zwei Spalten).
struct StatGrid<Content: View>: View {
    var columns = 2
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s, alignment: .top), count: columns),
                  alignment: .leading, spacing: Spacing.s) {
            content
        }
    }
}

/// Benannte Gruppe innerhalb einer Liste: kleine Überschrift mit Symbol und ein Raster darunter.
/// Mehrere Gruppen in einer `Section` ersetzen lange Listen gleichartiger Zeilen.
struct StatGroup<Content: View>: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var columns = 2
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionTitle(title: title, systemImage: systemImage)
            StatGrid(columns: columns) { content }
        }
        .padding(.vertical, Spacing.xs)
    }
}

/// Umschalter zwischen Gruppen einer Liste (z. B. Abfahrten | Lifte), damit nicht alles untereinander steht.
struct GroupPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(Motion.bouncy) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(.footnote, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? Theme.onAccent : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background {
                            if selected {
                                Capsule().fill(Theme.gradient(Theme.cobalt))
                                    .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
                                    .matchedGeometryEffect(id: "sel", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.gradient(Theme.cobaltSoft), in: Capsule())
        .sensoryFeedback(.selection, trigger: selection)
    }
}

#Preview {
    List {
        Section {
            StatGroup(title: "Schwünge", systemImage: "arrow.triangle.swap") {
                StatCell(title: "Anzahl", value: "42")
                StatCell(title: "Pro 100 m", value: "3,1")
                StatCell(title: "Bestzeit", value: "2:14", detail: "17. Jän. 2026", highlight: Theme.record)
            }
            StatGroup(title: "Linie", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                StatCell(title: "Spurbreite", value: "14 m", systemImage: "arrow.left.and.right")
                StatCell(title: "Gerade", value: "12 %")
            }
        }
        .themedRow()
    }
    .appScreen()
}
