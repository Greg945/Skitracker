import SwiftUI

struct MapScreen: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                title: "Karte Ischgl",
                systemImage: "map",
                message: "Die Offline-Karte mit Pisten, Liften und deinen Abfahrten kommt in Phase 3.")
                .navigationTitle("Karte")
        }
    }
}

#Preview { MapScreen() }
