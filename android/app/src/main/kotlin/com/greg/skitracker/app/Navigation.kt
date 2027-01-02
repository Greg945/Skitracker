package com.greg.skitracker.app

import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.staticCompositionLocalOf

/** Unterbildschirme über den Tabs (einfacher Stapel, ohne Navigations-Bibliothek). */
sealed interface Screen {
    data class DayDetail(val dayID: String) : Screen
    data class DayReplay(val dayID: String) : Screen
    data class ShareDay(val dayID: String) : Screen
    data class StravaExport(val dayID: String) : Screen
    data class Trip(val tripID: String) : Screen
    data class DayEdit(val dayID: String) : Screen
    data class DayRecap(val dayID: String) : Screen
    data class FriendProfile(val friendID: String) : Screen
    data class RunDetail(val dayID: String, val segmentIndex: Int) : Screen
    data class Element(val groupKey: String) : Screen
    data object Settings : Screen
    data object Tools : Screen
    data object PisteCollection : Screen
    data object WaitTimes : Screen
    data object LearnSnowboard : Screen
    data object Restaurants : Screen
    data object Webcams : Screen
    data class Restaurant(val placeID: String) : Screen
    data class SnowboardDrill(val drillID: String) : Screen
    data object PistePlan : Screen
    data object PisteCompare : Screen
    data object CrewRatings : Screen
    data object CollectionMap : Screen
    data object SensorDebug : Screen
    data object SensorLab : Screen
    data class SensorLabDetail(val sensor: com.greg.skitracker.core.sensors.LabSensor) : Screen
    data object Inclinometer : Screen
    data object Band : Screen
    data class BandRecording(val name: String) : Screen
    data object Coach : Screen
    /** [friendID]: Freund, der den Clip bekommt. */
    data class CoachFilm(val friendID: String? = null) : Screen
    data class CoachClip(val id: String) : Screen
    data object ReplayDiagnostics : Screen
    data object Emergency : Screen
    data object RecordingLogs : Screen
    data object Readiness : Screen
    data object ReplayCheck : Screen
    data object DetectionLab : Screen
    data class RecordingLog(val name: String) : Screen
    data object FusionCompare : Screen
    data class FusionCompareDetail(val dayID: String, val segmentIndex: Int) : Screen
}

class Navigator {
    /** Eine geöffnete Seite. [id] ist bei jedem Öffnen neu: Darunter merkt sich `RootScreen` Stelle, Filter und Aufgeklapptes. */
    data class Entry(val id: Long, val screen: Screen)

    // Beginnt bei der Uhrzeit, damit ein neuer Stapel (Handy gedreht) nie den gemerkten Zustand eines alten erbt.
    private var nextID = System.currentTimeMillis()
    val stack = mutableStateListOf<Entry>()
    val top: Screen? get() = stack.lastOrNull()?.screen
    fun push(screen: Screen) { stack.add(Entry(nextID++, screen)) }
    fun pop() { if (stack.isNotEmpty()) stack.removeAt(stack.lastIndex) }
    fun popTo(predicate: (Screen) -> Boolean) {
        while (stack.isNotEmpty() && !predicate(stack.last().screen)) stack.removeAt(stack.lastIndex)
    }
}

val LocalNavigator = staticCompositionLocalOf<Navigator> { error("Kein Navigator") }

/** Kurzweg für Compose. */
val navigator: Navigator @Composable get() = LocalNavigator.current
