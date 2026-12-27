import SwiftUI

/// Alle Kartenknöpfe hinter einem einzigen Knopf: Antippen fährt die Leiste nach unten aus, noch einmal antippen schließt sie.
/// Die Leiste liegt über allem darunter und verschiebt nichts; „Heute“ macht die Tafel solange klein.
struct MapMenu<Content: View>: View {
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    private let width: CGFloat = 48

    var body: some View {
        VStack(spacing: 0) {
            Button { withAnimation(Motion.enter) { isOpen.toggle() } } label: {
                Image(systemName: isOpen ? "xmark" : "square.3.layers.3d")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(MapMenuButtonStyle(height: width))
            .accessibilityLabel(isOpen ? "Kartenmenü schließen" : "Kartenmenü")
            .accessibilityHint(isOpen ? "" : "Standort, Sonne, Restaurants, WCs und Vollbild")
            .accessibilityIdentifier("map.menu")
            if isOpen {
                VStack(spacing: 0) {
                    Group(subviews: content) { buttons in
                        ForEach(buttons) { button in
                            Rectangle().fill(Theme.stroke).frame(width: 28, height: 1)
                            button
                        }
                    }
                }
                .buttonStyle(MapMenuButtonStyle())
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: width / 2, style: .continuous))
        .background { StickerShape(radius: width / 2) }
        .sensoryFeedback(.selection, trigger: isOpen)
        .accessibilityElement(children: .contain)
        .frame(height: width, alignment: .top)
    }
}

/// Ein Knopf in `MapMenu`.
private struct MapMenuButtonStyle: ButtonStyle {
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 48, height: height)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .contentShape(Rectangle())
    }
}

/// Schalter für eine Ebene der Karte: an = weißes Symbol auf der Farbe, die es auch auf der Karte hat.
struct MapLayerToggle: View {
    let title: LocalizedStringKey
    let systemImage: String
    var tint: Color = Theme.accent
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(isOn ? Theme.onAccent : Theme.textPrimary)
                .frame(width: 36, height: 36)
                .background { if isOn { Circle().fill(Theme.gradient(tint)) } }
        }
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "an" : "aus")
    }
}

#Preview {
    @Previewable @State var isOpen = true
    @Previewable @State var huts = true
    @Previewable @State var toilets = false
    MapMenu(isOpen: $isOpen) {
        Button {} label: { Image(systemName: "location") }
        MapLayerToggle(title: "Restaurants", systemImage: "fork.knife", tint: Theme.pine, isOn: $huts)
        MapLayerToggle(title: "WCs", systemImage: "toilet.fill", tint: Theme.cobaltDeep, isOn: $toilets)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Theme.page)
}
