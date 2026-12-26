import SwiftUI

/// Leerer Zustand („noch nichts da“): kleine Berglandschaft, Titel und ein Satz, was als Nächstes kommt.
/// `systemImage` bleibt für Aufrufer erhalten; die Landschaft ersetzt das Symbol.
struct PlaceholderView: View {
    let title: LocalizedStringKey
    var systemImage: String = ""
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: Spacing.xl) {
            PosterScene(motif: .gondola(0.2), clear: 20)
                .frame(maxWidth: .infinity).frame(height: 300)
            VStack(spacing: Spacing.s) {
                Text(title)
                    .appText(.title)
                    .foregroundStyle(Theme.textPrimary)
                Text(message)
                    .font(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Spacing.xxl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AppBackground() }
    }
}

#Preview {
    PlaceholderView(title: "Noch keine Skitage", systemImage: "calendar", message: "Starte unter „Heute“ deinen ersten Skitag.")
}
