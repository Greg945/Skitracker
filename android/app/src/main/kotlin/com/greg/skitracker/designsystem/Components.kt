package com.greg.skitracker.designsystem

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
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

/** Weiße, abgerundete Karte (wie `.card()` auf iOS). */
@Composable
fun AppCard(
    modifier: Modifier = Modifier,
    padding: Dp = Spacing.l,
    radius: Dp = Radius.l,
    onClick: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(radius)
    Surface(
        modifier = modifier.fillMaxWidth().let { if (onClick != null) it.clip(shape).clickable(onClick = onClick) else it },
        shape = shape,
        color = AppColors.surfaceRaised,
        shadowElevation = 2.dp,
    ) {
        Column(Modifier.padding(padding), verticalArrangement = Arrangement.spacedBy(Spacing.s), content = content)
    }
}

/** Abschnittsüberschrift. */
@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: @Composable RowScope.() -> Unit = {}) {
    Row(modifier.fillMaxWidth().padding(top = Spacing.s), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
        Spacer(Modifier.weight(1f))
        trailing()
    }
}

/** Eine Zahl mit Beschriftung. */
@Composable
fun Stat(label: String, value: String, modifier: Modifier = Modifier, icon: ImageVector? = null, tint: Color = AppColors.textPrimary) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            if (icon != null) Icon(icon, null, Modifier.size(14.dp), tint = AppColors.textTertiary)
            Text(label, style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary, maxLines = 1)
        }
        Text(value, style = MaterialTheme.typography.titleLarge, color = tint, maxLines = 1, overflow = TextOverflow.Ellipsis)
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

/** Hauptknopf mit Verlauf (Rosa → Violett). */
@Composable
fun PrimaryButton(text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, enabled: Boolean = true, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Radius.m)
    Box(
        modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (enabled) Brush.horizontalGradient(AppColors.ctaGradient) else Brush.horizontalGradient(listOf(AppColors.pause, AppColors.pause)))
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = Spacing.m + Spacing.xs),
        contentAlignment = Alignment.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            if (icon != null) Icon(icon, null, tint = AppColors.onInk)
            Text(text, color = AppColors.onInk, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
    }
}

@Composable
fun SecondaryButton(text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, tint: Color = AppColors.accent, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Radius.m)
    Box(
        modifier.fillMaxWidth().clip(shape).background(AppColors.field).clickable(onClick = onClick).padding(vertical = Spacing.m),
        contentAlignment = Alignment.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            if (icon != null) Icon(icon, null, tint = tint)
            Text(text, color = tint, fontWeight = FontWeight.Medium)
        }
    }
}

/** Kleines Schild über der Karte. */
@Composable
fun FrostChip(text: String, icon: ImageVector? = null) {
    Row(
        Modifier.clip(RoundedCornerShape(50)).background(AppColors.surface).padding(horizontal = Spacing.m, vertical = Spacing.xs + 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(14.dp), tint = AppColors.textSecondary)
        Text(text, style = MaterialTheme.typography.labelMedium, color = AppColors.textPrimary)
    }
}

/** Runder Knopf über der Karte. */
@Composable
fun RoundIconButton(icon: ImageVector, description: String, onClick: () -> Unit, tint: Color = AppColors.textPrimary) {
    Surface(shape = CircleShape, color = AppColors.surface, shadowElevation = 2.dp, modifier = Modifier.size(44.dp)) {
        IconButton(onClick = onClick) { Icon(icon, description, tint = tint) }
    }
}

/** Hinweisband (Fehler, Warnung, Info). */
@Composable
fun Banner(text: String, color: Color = AppColors.warning, icon: ImageVector? = null, onClick: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.s)).background(color.copy(alpha = 0.12f))
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }.padding(Spacing.m),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        if (icon != null) Icon(icon, null, tint = color)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = AppColors.textPrimary)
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
        drawArc(AppColors.field, 0f, 360f, false, topLeft, Size(d, d), style = Stroke(stroke))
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

/** Kopfzeile eines Unterbildschirms mit Zurück-Pfeil. */
@Composable
fun ScreenHeader(title: String, onBack: () -> Unit, trailing: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.xs, vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück", tint = AppColors.textPrimary) }
        Text(
            title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary,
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
