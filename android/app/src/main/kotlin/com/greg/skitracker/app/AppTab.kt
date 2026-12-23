package com.greg.skitracker.app

import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.ImageVector
import com.greg.skitracker.R
import com.greg.skitracker.designsystem.DoodleKind
import com.greg.skitracker.features.history.HistoryScreen
import com.greg.skitracker.features.mountain.MountainScreen
import com.greg.skitracker.features.profile.ProfileScreen
import com.greg.skitracker.features.today.TodayScreen

/**
 * Register aller Tabs, wie `ios/Skitracker/App/AppTab.swift`. Vier Bereiche, jeder mit eigenen Unter-Tabs: Heute
 * (Karte mit Live-Tafel), Berg (Skigebiet, Pisten, Navigation), Verlauf (Tage, Rekorde, Trends, Sprünge),
 * Profil (Ich, Crew, Abzeichen, Einstellungen). Neuer Bildschirm = neuer Fall hier + Paket unter `features/`.
 */
enum class AppTab(@StringRes val title: Int, val icon: ImageVector) {
    Today(R.string.tab_today, Icons.Filled.DownhillSkiing),
    Mountain(R.string.tab_mountain, Icons.Filled.Landscape),
    History(R.string.tab_history, Icons.Filled.BarChart),
    Profile(R.string.tab_profile, Icons.Filled.AccountCircle);

    @Composable
    fun Content() = when (this) {
        Today -> TodayScreen()
        Mountain -> MountainScreen()
        History -> HistoryScreen()
        Profile -> ProfileScreen()
    }
}

/** Wohin die App gerade zeigt: Tab und Unter-Seiten, damit Bildschirme einander öffnen können. */
class AppRouter {
    var tab by mutableStateOf(AppTab.Today)
    var mountainPage by mutableStateOf(MountainPage.OVERVIEW)
    var historyPage by mutableStateOf(HistoryPage.DAYS)
    var profilePage by mutableStateOf(ProfilePage.ME)
    /** Ziel, das ein anderer Bildschirm für „Navi“ vorgibt (z. B. „Hinführen“ zur nächsten Piste). */
    var pendingGoal by mutableStateOf<com.greg.skitracker.core.routing.NavigationService.Goal?>(null)

    /** Öffnet „Navi“ mit diesem Ziel. */
    fun guide(goal: com.greg.skitracker.core.routing.NavigationService.Goal) {
        pendingGoal = goal; mountainPage = MountainPage.NAVIGATE; tab = AppTab.Mountain
    }

    /** Doodle je Unterseite: der Kopf wechselt beim Blättern sein Bild. */
    enum class MountainPage(val doodle: DoodleKind) {
        OVERVIEW(DoodleKind.SUN), PISTES(DoodleKind.PEAK_FLAG), NAVIGATE(DoodleKind.SKIS), LIFTS(DoodleKind.GONDOLA), PLAN(DoodleKind.SNOWFLAKE)
    }

    enum class HistoryPage(val doodle: DoodleKind) {
        DAYS(DoodleKind.SQUIGGLE), RECORDS(DoodleKind.STAR), TRENDS(DoodleKind.PEAK_FLAG), JUMPS(DoodleKind.SKIS)
    }

    enum class ProfilePage(val doodle: DoodleKind) {
        ME(DoodleKind.GOGGLES), CREW(DoodleKind.SNOWMAN), BADGES(DoodleKind.STAR), SETTINGS(DoodleKind.SNOWFLAKE)
    }
}

typealias MountainPage = AppRouter.MountainPage
typealias HistoryPage = AppRouter.HistoryPage
typealias ProfilePage = AppRouter.ProfilePage
