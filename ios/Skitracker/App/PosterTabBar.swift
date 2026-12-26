import SwiftUI

/// Leiste am unteren Rand wie die Schriftzeile eines Plakats: vier Wörter, das gewählte weiß auf Nachtblau.
struct PosterTabBar: View {
    @Binding var tab: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { item in
                let selected = item == tab
                Button { tab = item } label: {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? .white : Theme.night)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background { if selected { Rectangle().fill(Theme.night) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Label(item.title, systemImage: item.systemImage) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // darüber hilft langes Drücken (große Anzeige), wie bei der iOS-Leiste
        .padding(.horizontal, Spacing.l)
        .padding(.top, 6)
        .background { Theme.paper.ignoresSafeArea(edges: .bottom) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}
