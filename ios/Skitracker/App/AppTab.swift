import SwiftUI

/// Register aller Tabs. Neuer Bildschirm = neuer Fall hier + Ordner in `Features/`.
/// Drei Bereiche: Heute (Karte mit Live-Tafel), Berg (Skigebiet), Saison (alle Skitage).
/// Einstellungen öffnen sich über das Zahnrad (`SettingsButton`).
enum AppTab: String, CaseIterable, Identifiable {
    case today, mountain, season

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .today: "Heute"
        case .mountain: "Berg"
        case .season: "Saison"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "figure.skiing.downhill"
        case .mountain: "mountain.2"
        case .season: "calendar"
        }
    }

    @ViewBuilder
    var content: some View {
        switch self {
        case .today: TodayView()
        case .mountain: MountainView()
        case .season: SeasonView()
        }
    }
}
