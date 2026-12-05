import SwiftUI

/// Register aller Tabs. Neuer Bildschirm = neuer Fall hier + Ordner in `Features/`.
enum AppTab: String, CaseIterable, Identifiable {
    case today, map, history, stats, settings

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .today: "Heute"
        case .map: "Karte"
        case .history: "Verlauf"
        case .stats: "Statistik"
        case .settings: "Einstellungen"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "figure.skiing.downhill"
        case .map: "map"
        case .history: "calendar"
        case .stats: "chart.bar"
        case .settings: "gearshape"
        }
    }

    @ViewBuilder
    var content: some View {
        switch self {
        case .today: TodayView()
        case .map: MapScreen()
        case .history: HistoryView()
        case .stats: StatsView()
        case .settings: SettingsView()
        }
    }
}
