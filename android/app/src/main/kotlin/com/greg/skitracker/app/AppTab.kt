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
    /** Notfall-Seite öffnen (Kurzbefehl). */
    var showsEmergency by androidx.compose.runtime.mutableStateOf(false)
    /** Gerade geöffneter Clip der KI-Technikanalyse (aus WhatsApp, Dateien …). */
    var openedClip by mutableStateOf<String?>(null)
    var tab by mutableStateOf(AppTab.Today)
    var mountainPage by mutableStateOf(MountainPage.OVERVIEW)
    var historyPage by mutableStateOf(HistoryPage.DAYS)
    var profilePage by mutableStateOf(ProfilePage.ME)
    /** „Heute“ zeigt die Karte oder den Pistenplan. */
    var mapMode by mutableStateOf(MapMode.MAP)
    /** Vollbild auf Heute: nur Karte bzw. Pistenplan bis an alle Ränder und ein Knopf zum Schließen. */
    var fullscreen by mutableStateOf(false)
    /** Welcher Winter in Verlauf und Profil zählt. */
    var seasonFilter by mutableStateOf<com.greg.skitracker.core.analysis.SeasonFilter>(com.greg.skitracker.core.analysis.SeasonFilter.Latest)
    /** Unter „Pisten & Lifte“: Lifte statt Pisten. */
    var showsLifts by mutableStateOf(false)
    /** Farbe, Stelle und Vorschlag unter „Pisten & Lifte“, damit die Liste nach einem Blick auf eine Piste noch dort steht. */
    var pisteLevel by mutableStateOf(com.greg.skitracker.core.analysis.PisteCollection.Level.BLUE)
    val pistesScroll = androidx.compose.foundation.ScrollState(0)
    val liftsScroll = androidx.compose.foundation.ScrollState(0)
    var nextPiste by mutableStateOf<Pair<com.greg.skitracker.core.analysis.PisteCollection.Item, Double>?>(null)
    /** Suche, Filter, Reihenfolge und Stelle der Restaurantliste, damit sie nach einem Blick in die Speisekarte noch stimmen. */
    var restaurantQuery by mutableStateOf("")
    var restaurantFilter by mutableStateOf(RestaurantFilter.ALL)
    var restaurantSort by mutableStateOf(RestaurantSort.NEAREST)
    val restaurantScroll = androidx.compose.foundation.ScrollState(0)
    /** Ziel, das ein anderer Bildschirm für „Navi“ vorgibt (z. B. „Hinführen“ zur nächsten Piste). */
    var pendingGoal by mutableStateOf<com.greg.skitracker.core.routing.NavigationService.Goal?>(null)
    /** Runde über neue Pisten, die ein anderer Bildschirm vorgibt (Stunden). */
    var pendingTourHours by mutableStateOf<Int?>(null)

    /** Diese Piste oder dieser Lift (`groupKey`) soll auf der Karte aufgehen (danach wieder null). */
    var mapTarget by mutableStateOf<String?>(null)

    /** Aus einer Liste zur Karte auf „Heute“. */
    fun showOnMap(groupKey: String) {
        mapMode = MapMode.MAP; tab = AppTab.Today; mapTarget = groupKey
    }

    /** Öffnet „Navi“ mit diesem Ziel. */
    fun guide(goal: com.greg.skitracker.core.routing.NavigationService.Goal) {
        pendingGoal = goal; mountainPage = MountainPage.NAVIGATE; tab = AppTab.Mountain
    }

    /** Doodle je Unterseite: der Kopf wechselt beim Blättern sein Bild. */
    enum class MountainPage(val doodle: DoodleKind) {
        OVERVIEW(DoodleKind.SUN), PISTES(DoodleKind.PEAK_FLAG), NAVIGATE(DoodleKind.SKIS)
    }

    enum class RestaurantFilter { ALL, MENU, PARTY, CALM }

    /** NEAREST gilt nur im Skigebiet, sonst nach Name. */
    enum class RestaurantSort { NEAREST, SCHNITZEL }

    enum class HistoryPage(val doodle: DoodleKind) {
        DAYS(DoodleKind.SQUIGGLE), BEST(DoodleKind.STAR)
    }

    enum class ProfilePage(val doodle: DoodleKind) {
        ME(DoodleKind.GOGGLES), CREW(DoodleKind.SNOWMAN)
    }

    enum class MapMode { MAP, PLAN }
}

typealias MountainPage = AppRouter.MountainPage
typealias HistoryPage = AppRouter.HistoryPage
typealias ProfilePage = AppRouter.ProfilePage
