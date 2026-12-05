import SwiftUI

struct StatsView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                title: "Statistik",
                systemImage: "chart.bar",
                message: "Welche Pisten du wie oft gefahren bist, Rekorde und Saisonwerte kommen ab Phase 3.")
                .navigationTitle("Statistik")
        }
    }
}

#Preview { StatsView() }
