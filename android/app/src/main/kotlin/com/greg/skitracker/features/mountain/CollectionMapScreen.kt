package com.greg.skitracker.features.mountain

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.map.MapHighlight
import com.greg.skitracker.core.map.MapOverlays
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.history.rememberSeasonTotals
import com.greg.skitracker.features.map.ElementSheet
import com.greg.skitracker.features.map.ResortMap
import com.greg.skitracker.features.today.selectionKey

/** Der Pisten-Fortschritt als Karte: die gefahrenen oder die fehlenden Pisten in ihrer Farbe, alle anderen blass (wie `CollectionMapView.swift`). */
@Composable
fun CollectionMapScreen() {
    val nav = navigator
    val resort = LocalContext.current.container.defaultResort ?: return
    val collection = withToday(rememberSeasonTotals())?.collection
    var showsMissing by rememberSaveable { mutableStateOf(false) }
    var element by rememberSaveable { mutableStateOf<String?>(null) }
    var marker by remember { mutableStateOf<GeoPoint?>(null) }
    val driven = collection?.drivenCount ?: 0
    val missing = (collection?.items?.size ?: 0) - driven
    // Einmal je Umschalten gebaut, nicht bei jedem Zeichnen
    val faded = remember(showsMissing, driven, collection == null) {
        val shown = collection?.items.orEmpty().filter { it.driven != showsMissing }.map { it.key }.toSet()
        if (collection == null) emptyList() else resort.pistes.filter { !it.isArea && it.groupKey !in shown }.map { it.line }
    }
    val highlight = remember(element) { element?.let { MapHighlight.of(it, resort) } }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(if (showsMissing) "Fehlende Pisten" else "Gefahrene Pisten", onBack = { nav.pop() })
        Box(Modifier.fillMaxSize()) {
            ResortMap(resort, Modifier.fillMaxSize(), coveredBottom = 0.2f, marker = marker, overlays = MapOverlays(faded = faded, highlight = highlight), onSelect = { element = selectionKey(it) })
            // Darunter liegt sonst das Pistenblatt.
            if (element == null && collection != null) Box(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(Spacing.m)) {
                AppCard(Modifier.fillMaxWidth(), padding = Spacing.m) {
                    GroupPicker(showsMissing, listOf(false to "Gefahren ($driven)", true to "Fehlen noch ($missing)"), { showsMissing = it })
                    if ((if (showsMissing) missing else driven) == 0) {
                        Text(
                            if (showsMissing) "Du bist alle Pisten mit Nummer gefahren!" else "Hier leuchten deine Pisten nach der ersten Abfahrt.",
                            fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary,
                        )
                    }
                    Text(resort.manifest.attribution, fontSize = 11.sp, color = AppColors.textTertiary)
                }
            }
            ElementSheet(element, { element = null; marker = null }) { marker = it }
        }
    }
}
