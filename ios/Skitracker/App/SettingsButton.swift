import SwiftUI

/// Zahnrad, das die Einstellungen als Blatt öffnet (kein eigener Tab).
struct SettingsButton: View {
    /// Milchig über Karte/Landschaft oder schlicht in der Navigationsleiste.
    var floating = false
    @State private var showSettings = false

    var body: some View {
        Group {
            if floating {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(RoundIconButtonStyle())
            } else {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
        }
        .accessibilityLabel("Einstellungen")
        .accessibilityIdentifier("open.settings")
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }
}
