package com.greg.skitracker.app

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.contentColorFor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.ui.platform.LocalContext
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.features.crew.FriendJoinHost
import com.greg.skitracker.features.debug.SensorDebugScreen
import com.greg.skitracker.features.debug.FusionCompareScreen
import com.greg.skitracker.features.debug.FusionCompareDetailScreen
import com.greg.skitracker.features.element.ElementDetailScreen
import com.greg.skitracker.features.history.DayDetailScreen
import com.greg.skitracker.features.history.RunDetailScreen
import com.greg.skitracker.features.map.LocalMainMap
import com.greg.skitracker.features.map.MainMap
import com.greg.skitracker.features.map.MainMapLayer
import com.greg.skitracker.features.mountain.PisteCollectionScreen
import com.greg.skitracker.features.mountain.PistePlanScreen
import com.greg.skitracker.features.mountain.WaitTimesScreen
import com.greg.skitracker.features.replay.DayReplayScreen
import com.greg.skitracker.features.safety.FallAlertHost
import com.greg.skitracker.features.settings.SettingsScreen
import com.greg.skitracker.features.share.ShareDayScreen
import com.greg.skitracker.features.share.StravaExportScreen

/** Hauptgerüst mit den vier Tabs und dem Stapel der Unterbildschirme (wie `RootView` auf iOS). */
@Composable
fun RootScreen(navigator: Navigator = remember { Navigator() }) {
    val router = LocalContext.current.container.router
    val mainMap = remember { MainMap() }
    CompositionLocalProvider(LocalNavigator provides navigator, LocalMainMap provides mainMap) {
        val entry = navigator.stack.lastOrNull()
        val top = entry?.screen
        // Verdeckte Seiten und Tabs werden abgebaut. Was sie mit `rememberSaveable` halten (Stelle, Filter, Aufgeklapptes), bleibt hier liegen.
        val pages = rememberSaveableStateHolder()
        val tabs = rememberSaveableStateHolder()
        val known = remember { mutableSetOf<Long>() }
        val open = navigator.stack.map { it.id }
        androidx.compose.runtime.LaunchedEffect(open) {
            // Geschlossene Seiten vergessen: Neu geöffnet beginnen sie oben.
            (known - open.toSet()).forEach { pages.removeState(it); known.remove(it) }
            known += open
        }
        // „Heute“ räumt beim Tabwechsel auf (Blatt über der Karte, gewählter Tag), merkt sich aber alles unter einer geöffneten Seite.
        androidx.compose.runtime.LaunchedEffect(router.tab) { if (router.tab != AppTab.Today) tabs.removeState(AppTab.Today.name) }
        androidx.compose.runtime.LaunchedEffect(router.showsEmergency) {
            if (router.showsEmergency) { router.showsEmergency = false; if (top != Screen.Emergency) navigator.push(Screen.Emergency) }
        }
        androidx.compose.runtime.LaunchedEffect(router.openedClip) {
            router.openedClip?.let { id -> router.openedClip = null; navigator.push(Screen.CoachClip(id)) }
        }
        BackHandler(enabled = top != null) { navigator.pop() }
        val full = router.fullscreen && router.tab == AppTab.Today
        // Kein `Scaffold`: Es ließe keine Berührung zur Karte darunter durch.
        Column(Modifier.fillMaxSize().background(AppColors.page)) {
            Box(Modifier.weight(1f).fillMaxWidth()) {
                // Bleibt auch unter anderen Tabs und Unterbildschirmen bestehen, dort versteckt.
                MainMapLayer(mainMap, visible = top == null && router.tab == AppTab.Today && router.mapMode == AppRouter.MapMode.MAP)
                // Oben reichen Karte und Köpfe bis unter die Statusleiste, den Abstand halten sie selbst (`statusBarsPadding`).
                if (top == null) CompositionLocalProvider(LocalContentColor provides contentColorFor(AppColors.page)) {
                    val tab = router.tab
                    tabs.SaveableStateProvider(tab.name) { tab.Content() }
                }
            }
            if (top == null && !full) NavigationBar(containerColor = AppColors.surfaceRaised) {
                AppTab.entries.forEach { tab ->
                    NavigationBarItem(
                        selected = tab == router.tab,
                        onClick = { router.tab = tab },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = AppColors.ink, selectedTextColor = AppColors.ink, indicatorColor = AppColors.marker,
                            unselectedIconColor = AppColors.textSecondary, unselectedTextColor = AppColors.textSecondary,
                        ),
                        icon = { Icon(tab.icon, contentDescription = null) },
                        label = { Text(stringResource(tab.title)) },
                    )
                }
            }
        }
        if (entry != null) pages.SaveableStateProvider(entry.id) {
            Box(Modifier.fillMaxSize().background(AppColors.background).systemBarsPadding()) {
                when (val top = entry.screen) {
                    is Screen.DayDetail -> DayDetailScreen(top.dayID)
                    is Screen.DayReplay -> DayReplayScreen(top.dayID)
                    is Screen.ShareDay -> ShareDayScreen(top.dayID)
                    is Screen.StravaExport -> StravaExportScreen(top.dayID)
                    is Screen.RunDetail -> RunDetailScreen(top.dayID, top.segmentIndex)
                    is Screen.Element -> ElementDetailScreen(top.groupKey)
                    Screen.Settings -> SettingsScreen()
                    Screen.Tools -> com.greg.skitracker.features.today.ToolsScreen()
                    Screen.PisteCollection -> PisteCollectionScreen()
                    Screen.WaitTimes -> WaitTimesScreen()
                    Screen.Restaurants -> com.greg.skitracker.features.restaurants.RestaurantsScreen()
                    Screen.Webcams -> com.greg.skitracker.features.mountain.WebcamsScreen()
                    is Screen.Restaurant -> com.greg.skitracker.features.restaurants.RestaurantScreen(top.placeID)
                    Screen.LearnSnowboard -> com.greg.skitracker.features.learn.LearnScreen()
                    is Screen.SnowboardDrill -> com.greg.skitracker.features.learn.DrillScreen(top.drillID)
                    is Screen.DayEdit -> com.greg.skitracker.features.history.DayEditScreen(top.dayID)
                    is Screen.DayRecap -> com.greg.skitracker.features.history.DayRecapScreen(top.dayID)
                    is Screen.FriendProfile -> com.greg.skitracker.features.profile.FriendProfileScreen(top.friendID)
                    Screen.PistePlan -> PistePlanScreen()
                    Screen.CollectionMap -> com.greg.skitracker.features.mountain.CollectionMapScreen()
                    Screen.PisteCompare -> com.greg.skitracker.features.mountain.PisteCompareScreen()
                    Screen.CrewRatings -> com.greg.skitracker.features.ratings.CrewRatingsScreen()
                    Screen.SensorDebug -> SensorDebugScreen()
                    Screen.SensorLab -> com.greg.skitracker.features.sensorlab.SensorLabScreen()
                    is Screen.SensorLabDetail -> com.greg.skitracker.features.sensorlab.SensorLabDetailScreen(top.sensor)
                    Screen.Inclinometer -> com.greg.skitracker.features.sensorlab.InclinometerScreen()
                    Screen.Band -> com.greg.skitracker.features.band.BandScreen()
                    is Screen.BandRecording -> com.greg.skitracker.features.band.BandRecordingScreen(top.name)
                    Screen.Coach -> com.greg.skitracker.features.coach.CoachScreen()
                    is Screen.CoachFilm -> com.greg.skitracker.features.coach.CoachFilmScreen(top.friendID)
                    is Screen.CoachClip -> com.greg.skitracker.features.coach.CoachClipScreen(top.id)
                    Screen.ReplayDiagnostics -> com.greg.skitracker.features.debug.ReplayDiagnosticsScreen()
                    is Screen.Trip -> com.greg.skitracker.features.history.TripScreen(top.tripID)
                    Screen.Emergency -> com.greg.skitracker.features.safety.EmergencyScreen()
                    Screen.Readiness -> com.greg.skitracker.features.settings.ReadinessScreen()
                    Screen.ReplayCheck -> com.greg.skitracker.features.debug.ReplayCheckScreen()
                    Screen.DetectionLab -> com.greg.skitracker.features.debug.DetectionLabScreen()
                    Screen.RecordingLogs -> com.greg.skitracker.features.debug.RecordingLogsScreen()
                    is Screen.RecordingLog -> com.greg.skitracker.features.debug.RecordingLogScreen(top.name)
                    Screen.FusionCompare -> FusionCompareScreen()
                    is Screen.FusionCompareDetail -> FusionCompareDetailScreen(top.dayID, top.segmentIndex)
                }
            }
        }
        // Einladung aus einem Link: erst nachfragen, dann teilen.
        FriendJoinHost()
        // „Alles in Ordnung?“ liegt über allem.
        FallAlertHost()
    }
}
