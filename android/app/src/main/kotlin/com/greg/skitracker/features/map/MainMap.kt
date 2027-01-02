package com.greg.skitracker.features.map

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.map.MapOverlays
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.matching.MapSelection
import com.greg.skitracker.core.store.DayRecord

/**
 * Die Karte von „Heute“. Sie wird nur einmal gebaut und liegt im Hauptgerüst unter den Tabs: Beim Verlassen von „Heute“ wird sie
 * versteckt und angehalten statt weggeworfen, sonst bliebe die Fläche bei jedem Wechsel zurück fast eine Sekunde leer.
 * „Heute“ sagt mit [show], was zu sehen ist; gezeichnet wird sie von [MainMapLayer].
 */
class MainMap {
    /** Was auf der Karte liegt; bewusst ohne Vergleich, das erledigt [ResortMap]. */
    class Content(
        val resort: Resort,
        val track: MapTrack?,
        val follow: FollowMode,
        val onFollowChange: (FollowMode) -> Unit,
        val marker: GeoPoint?,
        val overlays: MapOverlays,
        val onSelect: (MapSelection) -> Unit,
        val onPlace: (ResortPlace) -> Unit,
        val showsCompass: Boolean,
        val compassTop: Int,
    )

    internal var content by mutableStateOf<Content?>(null)
        private set

    /** Zuletzt geladene Spur, damit sie beim Zurückkommen nicht kurz verschwindet. Gilt nur für den unveränderten Tag. */
    private var lastTrack: Pair<DayRecord, MapTrack>? = null

    fun track(day: DayRecord?): MapTrack? = lastTrack?.takeIf { it.first == day }?.second

    fun remember(day: DayRecord, track: MapTrack) { lastTrack = day to track }

    @Composable
    fun show(content: Content) = SideEffect { this.content = content }
}

val LocalMainMap = staticCompositionLocalOf<MainMap> { error("MainMap fehlt") }

/** Zeichnet die Karte von „Heute“. [visible] = false: versteckt und angehalten, ohne Standort und ohne Rechenarbeit. */
@Composable
fun MainMapLayer(map: MainMap, visible: Boolean, modifier: Modifier = Modifier) {
    val content = map.content ?: return
    // Versteckt behält die Karte ihre Größe, auch wenn die Tab-Leiste gerade fehlt.
    val shown = remember { arrayOfNulls<Constraints>(1) }
    ResortMap(
        content.resort,
        modifier.layout { measurable, constraints ->
            if (visible || shown[0] == null) shown[0] = constraints
            val placeable = measurable.measure(shown[0] ?: constraints)
            layout(constraints.maxWidth, constraints.maxHeight) { placeable.place(0, 0) }
        }.fillMaxSize(),
        track = content.track, coveredBottom = 0.42f, follow = content.follow, onFollowChange = content.onFollowChange,
        marker = content.marker, overlays = content.overlays, onSelect = content.onSelect, onPlace = content.onPlace,
        showsCompass = content.showsCompass, compassTop = content.compassTop, active = visible,
    )
}
