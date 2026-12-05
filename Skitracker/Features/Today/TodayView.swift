import SwiftUI

struct TodayView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                title: "Skitag aufzeichnen",
                systemImage: "figure.skiing.downhill",
                message: "Start/Stopp und Live-Werte kommen in Phase 1. Sensoren und Replays kannst du schon unter Einstellungen → Diagnose ansehen.")
                .navigationTitle("Heute")
        }
    }
}

#Preview { TodayView() }
