import SwiftUI

/// Platzhalter für Bildschirme, die in einer späteren Phase gebaut werden.
struct PlaceholderView: View {
    let title: LocalizedStringKey
    let systemImage: String
    let message: LocalizedStringKey

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
    }
}

#Preview {
    PlaceholderView(title: "Karte", systemImage: "map", message: "Kommt in Phase 3.")
}
