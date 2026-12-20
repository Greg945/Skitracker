import SwiftUI

/// Register aller Tabs. Neuer Bildschirm = neuer Fall hier + Ordner in `Features/`.
/// Vier Bereiche, jeder mit eigenen Unter-Tabs: Heute (Karte mit Live-Tafel), Berg (Skigebiet,
/// Pisten, Navigation), Verlauf (Tage, Rekorde, Trends, Sprünge), Profil (Ich, Crew, Abzeichen, Einstellungen).
enum AppTab: String, CaseIterable, Identifiable {
    case today, mountain, history, profile

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .today: "Heute"
        case .mountain: "Berg"
        case .history: "Verlauf"
        case .profile: "Profil"
        }
    }

    var systemImage: String {
        switch self {
        case .today: "figure.skiing.downhill"
        case .mountain: "mountain.2.fill"
        case .history: "chart.bar.xaxis.ascending"
        case .profile: "person.crop.circle"
        }
    }

    @ViewBuilder
    var content: some View {
        switch self {
        case .today: TodayView()
        case .mountain: MountainView()
        case .history: HistoryView()
        case .profile: ProfileView()
        }
    }
}

/// Wohin die App gerade zeigt: Tab und Unter-Seiten, damit Bildschirme einander öffnen können
/// (z. B. „Route starten“ im Berg-Tab springt zu Heute).
@Observable
final class AppRouter {
    var tab: AppTab = .today
    var mountainPage: MountainPage = .overview
    var historyPage: HistoryPage = .days
    var profilePage: ProfilePage = .me

    enum MountainPage: Hashable { case overview, pistes, navigate, lifts, plan }
    enum HistoryPage: Hashable { case days, records, trends, jumps }
    enum ProfilePage: Hashable { case me, crew, badges, settings }
}

// MARK: - Doodle je Unterseite (der Kopf wechselt beim Blättern sein Bild)

extension AppRouter.MountainPage {
    var doodle: DoodleKind {
        switch self {
        case .overview: .sun
        case .pistes: .peakFlag
        case .navigate: .skis
        case .lifts: .gondola
        case .plan: .snowflake
        }
    }
}

extension AppRouter.HistoryPage {
    var doodle: DoodleKind {
        switch self {
        case .days: .squiggle
        case .records: .star
        case .trends: .peakFlag
        case .jumps: .skis
        }
    }
}

extension AppRouter.ProfilePage {
    var doodle: DoodleKind {
        switch self {
        case .me: .goggles
        case .crew: .snowman
        case .badges: .star
        case .settings: .snowflake
        }
    }
}
