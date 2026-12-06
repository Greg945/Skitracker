import SwiftUI

/// Leerer Zustand („noch nichts da“) im App-Stil.
struct PlaceholderView: View {
    let title: LocalizedStringKey
    let systemImage: String
    let message: LocalizedStringKey

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title).appText(.title).foregroundStyle(Theme.textPrimary)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(Theme.accentGradient)
                    .shadow(color: Theme.glowViolet.opacity(0.6), radius: 16)
            }
        } description: {
            Text(message).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AppBackground() }
    }
}

#Preview {
    PlaceholderView(title: "Karte", systemImage: "map", message: "Kommt in Phase 3.")
        .preferredColorScheme(.dark)
}
