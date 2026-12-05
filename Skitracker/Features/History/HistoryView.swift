import SwiftUI

struct HistoryView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                title: "Noch keine Skitage",
                systemImage: "calendar",
                message: "Hier erscheinen deine Skitage und jede einzelne Abfahrt.")
                .navigationTitle("Verlauf")
        }
    }
}

#Preview { HistoryView() }
