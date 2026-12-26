import SwiftUI

/// Register aller Tabs. Neuer Bildschirm = neuer Fall hier + Ordner in `Features/`.
/// Vier Bereiche: Heute (Karte oder Pistenplan mit Live-Tafel), Berg (Übersicht, Pisten & Lifte, Navi),
/// Verlauf (Tage, Bestwerte), Profil (Ich, Crew). Einstellungen überall über das Zahnrad.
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

    /// Welcher Winter unter „Verlauf“ und „Profil“ zählt.
    var season: SeasonFilter = .latest
    /// „Heute“ zeigt die Karte oder den offiziellen Pistenplan.
    var mapMode: MapMode = .map
    /// Dieser Skitag soll im Verlauf aufgehen (danach wieder nil).
    var openDay: UUID?
    /// Diese Piste oder dieser Lift soll auf der Karte aufgehen (danach wieder nil).
    var mapTarget: MapSelection?
    /// Dieses Ziel soll die Navi planen und zeigen (danach wieder nil).
    var plannedGoal: NavigationService.Goal?
    /// Notfall-Blatt auf „Heute“ (Knopf oder Siri).
    var showsEmergency = false

    /// Aus einer Liste zur Karte auf „Heute“.
    func showOnMap(_ selection: MapSelection) {
        mapMode = .map
        tab = .today
        mapTarget = selection
    }

    /// Route zu diesem Ziel in der Navi ansehen, ohne sie zu starten.
    func plan(to goal: NavigationService.Goal) {
        plannedGoal = goal
        mountainPage = .navigate
        tab = .mountain
    }

    enum MountainPage: Hashable { case overview, pistes, navigate }
    enum HistoryPage: Hashable { case days, best }
    enum ProfilePage: Hashable { case me, crew }
    enum MapMode: Hashable { case map, plan }
}

// MARK: - Doodle je Unterseite (der Kopf wechselt beim Blättern sein Bild)

extension AppRouter.MountainPage {
    var doodle: DoodleKind {
        switch self {
        case .overview: .sun
        case .pistes: .peakFlag
        case .navigate: .skis
        }
    }
}

extension AppRouter.HistoryPage {
    var doodle: DoodleKind {
        switch self {
        case .days: .squiggle
        case .best: .star
        }
    }
}

extension AppRouter.ProfilePage {
    var doodle: DoodleKind {
        switch self {
        case .me: .goggles
        case .crew: .snowman
        }
    }
}
