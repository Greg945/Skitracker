import SwiftUI

/// Zahnrad, das die Einstellungen als Blatt öffnet (kein eigener Tab).
struct SettingsButton: View {
    /// Milchig über Karte/Landschaft oder schlicht in der Navigationsleiste.
    var floating = false
    @Environment(AppEnvironment.self) private var environment
    @State private var showSettings = false

    var body: some View {
        Group {
            if floating {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(RoundIconButtonStyle())
                    .overlay(alignment: .topTrailing) {
                        // Neue Version auf GitHub
                        if hasUpdate {
                            Circle().fill(Theme.marker).frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border))
                                .accessibilityHidden(true)
                        }
                    }
            } else {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
        }
        .accessibilityLabel("Einstellungen")
        .accessibilityValue(hasUpdate ? "Update verfügbar" : "")
        .accessibilityIdentifier("open.settings")
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private var hasUpdate: Bool { environment.updates.available != nil }
}
