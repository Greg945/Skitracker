package com.greg.skitracker.designsystem

import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.Role
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.animation.fadeOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.expandVertically
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.offset
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.core.tracking.Segment

/**
 * Sticker-Tafel (wie `.card()` auf iOS): Füllung, 1,5 dp Tinte-Rand und dahinter eine versetzte Tinte-Kopie als
 * harter Schatten. Kein Blur.
 */
@Composable
fun AppCard(
    modifier: Modifier = Modifier,
    padding: Dp = Spacing.l,
    radius: Dp = Radius.l,
    fill: Color = AppColors.surface,
    onClick: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(radius)
    Column(
        modifier.fillMaxWidth().padding(end = Sticker.offset, bottom = Sticker.offset)
            .sticker(shape, fill)
            .let { if (onClick != null) it.clip(shape).clickable(onClick = onClick) else it }
            .padding(padding),
        verticalArrangement = Arrangement.spacedBy(Spacing.s),
        content = content,
    )
}

/** Fläche eines Stickers: harter Schatten (versetzt), Füllung, Tinte-Rand. */
fun Modifier.sticker(shape: Shape, fill: Color, offset: Dp = Sticker.offset, pressed: Boolean = false): Modifier =
    drawBehind {
        val o = if (pressed) 1.dp.toPx() else offset.toPx()
        val outline = shape.createOutline(size, layoutDirection, this)
        translate(o, o) { drawOutline(outline, AppColors.hardShadow) }
    }.background(AppColors.gradient(fill), shape).border(Sticker.border, AppColors.outline, shape)

/** Abschnittsüberschrift. */
@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: @Composable RowScope.() -> Unit = {}) {
    Row(modifier.fillMaxWidth().padding(top = Spacing.s), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = AppText.eyebrow, color = AppColors.textPrimary)
        Spacer(Modifier.weight(1f))
        trailing()
    }
}

/** Eine Zahl mit Beschriftung. */
@Composable
fun Stat(label: String, value: String, modifier: Modifier = Modifier, icon: ImageVector? = null, tint: Color = AppColors.textPrimary, labelColor: Color = AppColors.textSecondary) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            if (icon != null) Icon(icon, null, Modifier.size(14.dp), tint = AppColors.textTertiary)
            Text(label, style = MaterialTheme.typography.labelMedium, color = labelColor, maxLines = 1)
        }
        Text(value, style = AppText.metricSmall, color = tint, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** Raster aus Kennzahlen, zwei oder drei Spalten. */
@Composable
fun StatGrid(items: List<Pair<String, String>>, columns: Int = 3, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
        items.chunked(columns).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                row.forEach { (label, value) -> Stat(label, value, Modifier.weight(1f)) }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** Hauptaktion: rote Kapsel als Sticker, drückt sich beim Antippen in den Schatten. */
@Composable
fun PrimaryButton(
    text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, enabled: Boolean = true,
    fill: Color = AppColors.violet, onClick: () -> Unit,
) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val haptics = LocalHapticFeedback.current
    val shift = if (pressed) Sticker.offset else 0.dp
    val color = if (enabled) fill else AppColors.pause
    Box(
        modifier.fillMaxWidth().padding(end = Sticker.offset, bottom = Sticker.offset).height(56.dp)
            .offset(shift, shift)
            .sticker(CircleShape, color, pressed = pressed)
            .clip(CircleShape)
            .clickable(source, indication = null, enabled = enabled) { haptics.performHapticFeedback(HapticFeedbackType.LongPress); onClick() },
        contentAlignment = Alignment.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            if (icon != null) Icon(icon, null, tint = AppColors.onFill(fill))
            Text(text, color = AppColors.onFill(fill), style = AppText.headline)
        }
    }
}

/** Zweite Aktion: weiße Sticker-Kapsel. */
@Composable
fun SecondaryButton(text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, tint: Color = AppColors.textPrimary, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val shift = if (pressed) Sticker.offset else 0.dp
    Box(
        modifier.fillMaxWidth().padding(end = Sticker.offset, bottom = Sticker.offset).height(56.dp)
            .offset(shift, shift)
            .sticker(CircleShape, AppColors.surfaceRaised, pressed = pressed)
            .clip(CircleShape)
            .clickable(source, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            if (icon != null) Icon(icon, null, tint = tint)
            Text(text, color = tint, style = AppText.headline)
        }
    }
}

/** Kleines Schild über der Karte. */
@Composable
fun FrostChip(text: String, icon: ImageVector? = null) {
    Row(
        Modifier.padding(end = 2.dp, bottom = 2.dp).sticker(CircleShape, AppColors.surface, offset = 2.dp)
            .padding(horizontal = Spacing.m, vertical = Spacing.xs + 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(14.dp), tint = AppColors.textSecondary)
        Text(text, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
    }
}

/** Runder Knopf: milchig über der Karte oder dunkel (Tinte, Mint-Symbol). */
@Composable
fun RoundIconButton(
    icon: ImageVector, description: String, onClick: () -> Unit, tint: Color = AppColors.textPrimary,
    dark: Boolean = false, size: Dp = 44.dp,
) {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val shift = if (pressed) 2.dp else 0.dp
    Box(
        Modifier.padding(end = Sticker.offset, bottom = Sticker.offset).size(size).offset(shift, shift)
            .sticker(CircleShape, if (dark) AppColors.ink else AppColors.surface, pressed = pressed)
            .clip(CircleShape).clickable(source, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, description, tint = if (dark) AppColors.marker else tint, modifier = Modifier.size(size * 0.45f))
    }
}

/** Karte zum Aufklappen: Titel, kurze Angabe rechts, Inhalt erst auf Antippen (wie `FoldCard` auf iOS). */
@Composable
fun FoldCard(title: String, summary: String? = null, initiallyOpen: Boolean = false, padding: Dp = Spacing.m, content: @Composable ColumnScope.() -> Unit) {
    var open by androidx.compose.runtime.saveable.rememberSaveable(title) { androidx.compose.runtime.mutableStateOf(initiallyOpen) }
    AppCard(padding = padding) {
        Row(
            Modifier.fillMaxWidth().clickable { open = !open }.padding(vertical = Spacing.xs),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
        ) {
            // Der Titel bekommt zuerst Platz, sonst bricht ihn eine lange Zusammenfassung mitten im Wort um.
            Text(title, if (summary == null) Modifier.weight(1f) else Modifier, style = AppText.headline, color = AppColors.textPrimary)
            summary?.let {
                Text(
                    it, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = AppColors.textSecondary,
                    textAlign = androidx.compose.ui.text.style.TextAlign.End,
                )
            }
            Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, if (open) "Einklappen" else "Aufklappen", tint = AppColors.textSecondary)
        }
        if (open) content()
    }
}

/**
 * Alle Kartenknöpfe hinter einem einzigen Knopf (wie `MapMenu` auf iOS): Antippen fährt die Leiste nach unten aus, noch
 * einmal antippen schließt sie. Sie liegt über allem darunter und verschiebt nichts; „Heute“ macht die Tafel solange klein.
 */
@Composable
fun MapMenu(isOpen: Boolean, onToggle: () -> Unit, modifier: Modifier = Modifier, buttons: List<@Composable () -> Unit>) {
    val shape = RoundedCornerShape(24.dp)
    // Nach außen nur so hoch wie der Knopf; der Rest ragt darüber hinaus und bleibt antippbar.
    Box(modifier.padding(end = Sticker.offset).size(48.dp).wrapContentHeight(Alignment.Top, unbounded = true)) {
        Column(Modifier.width(48.dp).sticker(shape, AppColors.surface).clip(shape), horizontalAlignment = Alignment.CenterHorizontally) {
            MapControlButton(if (isOpen) Icons.Filled.Close else Icons.Filled.Layers, if (isOpen) "Kartenmenü schließen" else "Kartenmenü", height = 48.dp, onClick = onToggle)
            AnimatedVisibility(isOpen, enter = expandVertically(expandFrom = Alignment.Top) + fadeIn(), exit = shrinkVertically(shrinkTowards = Alignment.Top) + fadeOut()) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    for (button in buttons) {
                        Box(Modifier.size(28.dp, 1.dp).background(AppColors.stroke))
                        button()
                    }
                }
            }
        }
    }
}

/** Ein Knopf in [MapMenu]. */
@Composable
fun MapControlButton(icon: ImageVector, description: String, tint: Color = AppColors.textPrimary, height: Dp = 52.dp, onClick: () -> Unit) {
    Box(Modifier.size(48.dp, height).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, description, tint = tint, modifier = Modifier.size(22.dp))
    }
}

/** Schalter für eine Ebene der Karte: an = weißes Symbol auf der Farbe, die es auch auf der Karte hat. */
@Composable
fun MapLayerToggle(title: String, icon: ImageVector, isOn: Boolean, tint: Color = AppColors.accent, onChange: (Boolean) -> Unit) {
    Box(
        Modifier.size(48.dp, 52.dp).toggleable(isOn, role = Role.Switch, onValueChange = onChange).semantics { contentDescription = title },
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(36.dp).then(if (isOn) Modifier.background(AppColors.gradient(tint), CircleShape) else Modifier), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = if (isOn) AppColors.onAccent else AppColors.textPrimary, modifier = Modifier.size(20.dp))
        }
    }
}

/** Hinweisband (Fehler, Warnung, Info). */
@Composable
fun Banner(text: String, color: Color = AppColors.warning, icon: ImageVector? = null, onClick: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.s)).background(color.copy(alpha = 0.12f))
            .border(1.5.dp, color.copy(alpha = 0.5f), RoundedCornerShape(Radius.s))
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }.padding(Spacing.m),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        if (icon != null) Icon(icon, null, tint = color)
        Text(text, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
    }
}

/** Farbiger Punkt (Pistenfarbe, Abschnittsart). */
@Composable
fun Dot(color: Color, size: Dp = 10.dp) {
    Box(Modifier.size(size).clip(CircleShape).background(color))
}

/** Fortschritt als Ring. */
@Composable
fun ProgressRing(progress: Double, modifier: Modifier = Modifier.size(56.dp), color: Color = AppColors.accent) {
    Canvas(modifier) {
        val stroke = 6.dp.toPx()
        val d = size.minDimension - stroke
        val topLeft = Offset((size.width - d) / 2, (size.height - d) / 2)
        drawArc(AppColors.cobaltSoft, 0f, 360f, false, topLeft, Size(d, d), style = Stroke(stroke))
        drawArc(color, -90f, (360 * progress.coerceIn(0.0, 1.0)).toFloat(), false, topLeft, Size(d, d), style = Stroke(stroke, cap = StrokeCap.Round))
    }
}

/** Der Tag als farbiges Band: jede Farbe ein Abschnitt, Breite nach Dauer. */
@Composable
fun SegmentTimeline(segments: List<Segment>, modifier: Modifier = Modifier) {
    val total = segments.sumOf { it.duration }.coerceAtLeast(1.0)
    Row(modifier.fillMaxWidth().height(12.dp).clip(RoundedCornerShape(6.dp))) {
        for (s in segments) {
            val w = (s.duration / total).toFloat()
            if (w > 0f) Box(Modifier.weight(w).height(12.dp).background(s.kind.color))
        }
    }
}

/** Zeile einer Gruppe, die zu einer eigenen Seite führt. [detail] nur für einen Zustand („Aus“), nie als Erklärung des Titels. */
@Composable
fun LinkRow(title: String, icon: ImageVector, detail: String? = null, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClick = onClick),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Box(Modifier.size(36.dp).background(AppColors.gradient(AppColors.cobalt), CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = AppColors.onAccent, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            detail?.let { Text(it, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary) }
        }
        Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
    }
}

/** Kopfzeile eines Unterbildschirms mit Zurück-Pfeil. */
@Composable
fun ScreenHeader(title: String, onBack: () -> Unit, trailing: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.xs, vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück", tint = AppColors.textPrimary) }
        Text(
            title, style = AppText.title, color = AppColors.textPrimary,
            modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        trailing()
        Spacer(Modifier.width(Spacing.xs))
    }
}

/** Kennzahlenzeile: Beschriftung links, Wert rechts. */
@Composable
fun ValueRow(label: String, value: String, modifier: Modifier = Modifier, icon: ImageVector? = null, color: Color = AppColors.textPrimary) {
    Row(modifier.fillMaxWidth().padding(vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        if (icon != null) Icon(icon, null, Modifier.size(18.dp), tint = AppColors.textTertiary)
        Text(label, color = AppColors.textSecondary, modifier = Modifier.weight(1f))
        Text(value, color = color, fontWeight = FontWeight.Medium)
    }
}
