package com.greg.skitracker.features.map

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.container
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.map.MapHighlight
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.Sticker
import com.greg.skitracker.features.element.ElementDetailContent
import com.greg.skitracker.features.element.shortTitleForGroup
import com.greg.skitracker.core.domain.ResortPlace

/** Ganz aufgezogen bleibt oben ein Streifen Karte stehen. */
private const val LARGE = 0.92f

/**
 * Pistenblatt über einer Karte (wie `ElementSheet.swift`): Halb offen bleibt die Karte dahinter beweglich, und Antippen
 * einer anderen Piste, Hütte oder eines WCs ([ResortPlace.key]) tauscht nur den Inhalt. Bewusst kein `ModalBottomSheet`, das sperrt die Karte dahinter.
 */
@Composable
fun ElementSheet(groupKey: String?, onClose: () -> Unit, onMarker: (GeoPoint?) -> Unit) {
    val c = LocalContext.current.container
    val resort = c.defaultResort ?: return
    if (groupKey == null) return
    val place = if (groupKey.startsWith(ResortPlace.KEY_PREFIX)) c.places.firstOrNull { it.key == groupKey } ?: return else null
    BackHandler(onBack = onClose)
    var large by remember { mutableStateOf(false) }
    var drag by remember { mutableFloatStateOf(0f) }
    val density = LocalDensity.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val full = maxHeight
        val base = full * if (large) LARGE else MapHighlight.SHEET_FRACTION
        val target = with(density) { (base.toPx() - drag).toDp() }.coerceIn(80.dp, full * LARGE)
        val height by animateDpAsState(
            target, if (drag == 0f) spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessMediumLow) else spring(stiffness = Spring.StiffnessHigh), label = "element",
        )
        val shape = RoundedCornerShape(topStart = Radius.xl, topEnd = Radius.xl)
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(height)
                .background(AppColors.page, shape).border(Sticker.border, AppColors.outline, shape),
        ) {
            Column(
                Modifier.fillMaxWidth().pointerInput(full) {
                    detectVerticalDragGestures(
                        onDragEnd = {
                            val share = ((if (large) LARGE else MapHighlight.SHEET_FRACTION) * full.toPx() - drag) / full.toPx()
                            when {
                                share < MapHighlight.SHEET_FRACTION * 0.65f -> onClose()
                                else -> large = share > (LARGE + MapHighlight.SHEET_FRACTION) / 2 || (!large && share > MapHighlight.SHEET_FRACTION + 0.12f)
                            }
                            drag = 0f
                        },
                        onDragCancel = { drag = 0f },
                    ) { _, dy -> drag += dy }
                },
            ) {
                Box(Modifier.fillMaxWidth().padding(top = Spacing.s), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(width = 44.dp, height = 5.dp).background(AppColors.ink, CircleShape))
                }
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.l, vertical = Spacing.xs),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
                ) {
                    Text(place?.let { if (it.kind == ResortPlace.Kind.TOILET) "WC" else "Restaurant" } ?: resort.shortTitleForGroup(groupKey), Modifier.weight(1f), style = AppText.title, color = AppColors.textPrimary, maxLines = 2)
                    RoundIconButton(Icons.Filled.Close, "Schließen", onClose, size = 40.dp)
                }
            }
            if (place != null) key(groupKey) { PlaceDetailContent(place, resort, Modifier.fillMaxWidth().weight(1f), onClose) }
            else key(groupKey) { ElementDetailContent(groupKey, Modifier.fillMaxWidth().weight(1f), isOverMap = true, onLeave = onClose, onMarker = onMarker) }
        }
    }
}
