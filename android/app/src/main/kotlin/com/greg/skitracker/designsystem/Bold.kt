package com.greg.skitracker.designsystem

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.CallMade
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withTimeoutOrNull

// Bausteine im Stil „Kobalt & Violett“ (wie `Bold.swift`): große Zahlen, Kacheln mit Mini-Grafik, Unter-Tabs, Fortschritt.

/** Große Zahl mit kleiner Einheit daneben („4.049 m“). */
@Composable
fun BigNumber(value: String, unit: String? = null, style: TextStyle = AppText.metric, color: Color = AppColors.textPrimary, unitColor: Color = AppColors.textSecondary, modifier: Modifier = Modifier) {
    Row(modifier, verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(value, style = style, color = color, maxLines = 1, softWrap = false, overflow = TextOverflow.Visible, modifier = Modifier.alignByBaseline())
        if (!unit.isNullOrEmpty()) Text(unit, style = AppText.unit, color = unitColor, maxLines = 1, modifier = Modifier.alignByBaseline())
    }
}

/** Formatierter Wert wie „12,4 km“, in Zahl und Einheit zerlegt. */
@Composable
fun BigNumber(formatted: String, style: TextStyle = AppText.metric, color: Color = AppColors.textPrimary, unitColor: Color = AppColors.textSecondary, modifier: Modifier = Modifier) {
    val (v, u) = splitUnit(formatted)
    BigNumber(v, u, style, color, unitColor, modifier)
}

/** Zerlegt „12,4 km“ in („12,4“, „km“); nur, wenn hinten wirklich eine Einheit (ohne Ziffern) steht. */
fun splitUnit(text: String): Pair<String, String?> {
    val space = text.lastIndexOf(' ')
    if (space < 0) return text to null
    val unit = text.substring(space + 1)
    if (unit.isEmpty() || unit.any { it.isDigit() }) return text to null
    return text.substring(0, space) to unit
}

/** Antippbar mit Feder (0,96) und leichter Vibration, für Karten und Kacheln. */
@Composable
fun Modifier.pressable(onClick: () -> Unit): Modifier {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val haptics = LocalHapticFeedback.current
    val s = remember { Animatable(1f) }
    LaunchedEffect(pressed) { s.animateTo(if (pressed) 0.96f else 1f, spring(dampingRatio = 0.6f, stiffness = Spring.StiffnessMedium)) }
    return this.scale(s.value).clickable(source, indication = null) {
        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove); onClick()
    }
}

/** Eine Option der Unter-Tabs. */
data class TabOption<T>(val value: T, val title: String, val icon: ImageVector? = null)

/** Unter-Tabs als Pillen in einer waagerechten Leiste; die Auswahl ist ein Kobalt-Sticker. */
@Composable
fun <T> SegmentTabs(selection: T, options: List<TabOption<T>>, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val haptics = LocalHapticFeedback.current
    val tight = options.size > 3   // sonst steht der letzte Tab außerhalb des Bildschirms
    Row(
        modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Spacing.l, vertical = Spacing.xs),
        horizontalArrangement = Arrangement.spacedBy(if (tight) Spacing.xs else Spacing.s),
    ) {
        for (o in options) {
            val selected = o.value == selection
            Row(
                Modifier.padding(end = if (selected) 2.5.dp else 0.dp, bottom = if (selected) 2.5.dp else 0.dp)
                    .height(38.dp)
                    .then(
                        if (selected) Modifier.sticker(CircleShape, AppColors.cobalt, offset = 2.5.dp)
                        else Modifier.background(AppColors.gradient(AppColors.surface), CircleShape).border(1.5.dp, AppColors.stroke, CircleShape),
                    )
                    .pressable { if (!selected) { haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove); onSelect(o.value) } }
                    .padding(horizontal = if (tight) Spacing.s + 2.dp else Spacing.m + 2.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
            ) {
                val tint = if (selected) AppColors.onAccent else AppColors.textSecondary
                if (!tight) o.icon?.let { Icon(it, null, tint = tint, modifier = Modifier.size(14.dp)) }
                Text(o.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = tint, maxLines = 1)
            }
        }
    }
}

/** Kleine Grafik unten in einer Kennzahl-Kachel. */
sealed interface MiniChart {
    data class Bars(val values: List<Double>, val highlight: Int? = null) : MiniChart
    data class Line(val values: List<Double>, val markMax: Boolean = false) : MiniChart
    data class Dots(val filled: Int, val total: Int) : MiniChart
    data class Split(val values: List<Double>, val colors: List<Color>) : MiniChart
}

@Composable
fun MiniChartView(chart: MiniChart, tint: Color = AppColors.cobalt) {
    when (chart) {
        is MiniChart.Bars -> {
            val maxV = maxOf(chart.values.maxOrNull() ?: 1.0, 0.0001)
            Row(Modifier.fillMaxWidth().height(22.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                chart.values.forEachIndexed { i, v ->
                    val color = if (i == chart.highlight) AppColors.ink else tint.copy(alpha = if (chart.highlight == null) 0.85f else 0.45f)
                    Box(Modifier.weight(1f).height(maxOf(3.0, 22 * v / maxV).dp).background(color, RoundedCornerShape(1.5.dp)))
                }
            }
        }
        is MiniChart.Line -> Canvas(Modifier.fillMaxWidth().height(22.dp)) {
            val v = chart.values
            if (v.size < 2) return@Canvas
            val lo = v.min()
            val hi = v.max()
            val range = maxOf(hi - lo, 0.0001)
            fun pt(i: Int) = Offset(size.width * i / (v.size - 1), (3.dp.toPx() + (1 - (v[i] - lo) / range) * (size.height - 6.dp.toPx())).toFloat())
            val path = Path().apply { moveTo(pt(0).x, pt(0).y); for (i in 1 until v.size) lineTo(pt(i).x, pt(i).y) }
            drawPath(path, tint, style = Stroke(2.2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            val m = pt(if (chart.markMax) v.indexOf(hi) else v.size - 1)
            drawCircle(AppColors.marker, 4.dp.toPx(), m)
            drawCircle(AppColors.ink, 4.dp.toPx(), m, style = Stroke(1.5.dp.toPx()))
        }
        is MiniChart.Dots -> Row(Modifier.height(22.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            val count = minOf(maxOf(chart.total, chart.filled), 14)
            for (i in 0 until count) {
                Box(
                    Modifier.size(7.dp).background(if (i < chart.filled) tint else AppColors.surface, CircleShape)
                        .border(1.5.dp, if (i == chart.filled - 1) AppColors.ink else Color.Transparent, CircleShape),
                )
            }
        }
        is MiniChart.Split -> {
            val total = maxOf(chart.values.sum(), 0.0001)
            Row(Modifier.fillMaxWidth().padding(vertical = 7.dp).height(8.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                chart.values.forEachIndexed { i, v ->
                    if (v > 0) Box(Modifier.weight((v / total).toFloat().coerceAtLeast(0.02f)).height(8.dp).background(chart.colors[i % chart.colors.size], CircleShape))
                }
            }
        }
    }
}

/** Einheitliche Farbe aller Kacheln eines [TileGrid]; null = jede behält ihre eigene. */
private val LocalTileFill = compositionLocalOf<Color?> { null }

/** Kennzahl-Kachel (eisblau; Abfahrten und Höhenmeter bergab hellrot): Symbol und Etikett oben, große Zahl, Mini-Grafik unten. Antippbar, wenn [onClick] gesetzt ist. */
@Composable
fun StatTile(
    title: String, value: String, modifier: Modifier = Modifier, unit: String? = null, icon: ImageVector? = null,
    chart: MiniChart? = null, tint: Color = AppColors.cobalt, detail: String? = null,
    fill: Color = AppColors.cobaltSoft, onClick: (() -> Unit)? = null,
) {
    val shape = RoundedCornerShape(Radius.m)
    Column(
        modifier.fillMaxWidth().let { if (onClick != null) it.pressable(onClick) else it }
            .background(AppColors.gradient(LocalTileFill.current ?: fill), shape).border(1.5.dp, AppColors.outline, shape).padding(Spacing.m),
        verticalArrangement = Arrangement.spacedBy(Spacing.xs),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            icon?.let { Icon(it, null, tint = AppColors.accentText, modifier = Modifier.size(12.dp)) }
            Text(title, style = AppText.eyebrow, color = AppColors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            if (onClick != null) Icon(Icons.AutoMirrored.Filled.CallMade, null, tint = AppColors.textTertiary, modifier = Modifier.size(12.dp))
        }
        if (unit != null) BigNumber(value, unit, AppText.metricSmall) else BigNumber(formatted = value, style = AppText.metricSmall)
        detail?.let { Text(it, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textTertiary, maxLines = 1) }
        chart?.let { Box(Modifier.padding(top = 2.dp)) { MiniChartView(it, tint) } }
    }
}

/** Raster aus Kacheln (gleich breite Spalten). [tinted] = false: weiße Kacheln, für kräftige Tafeln. */
@Composable
fun TileGrid(columns: Int = 3, tiles: List<@Composable (Modifier) -> Unit>, tinted: Boolean = true) = CompositionLocalProvider(LocalTileFill provides if (tinted) null else AppColors.surface) {
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        tiles.chunked(columns).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                row.forEach { it(Modifier.weight(1f)) }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** Ring mit Prozentzahl in der Mitte. */
@Composable
fun PercentRing(progress: Double, size: Dp = 84.dp, lineWidth: Dp = 10.dp, color: Color = AppColors.cobalt) {
    val shown = remember { Animatable(0f) }
    LaunchedEffect(progress) { shown.animateTo(progress.toFloat().coerceIn(0f, 1f), spring(dampingRatio = 0.62f, stiffness = Spring.StiffnessLow)) }
    Box(Modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val lw = lineWidth.toPx()
            val d = this.size.minDimension - lw
            val tl = Offset((this.size.width - d) / 2, (this.size.height - d) / 2)
            drawArc(AppColors.cobaltSoft, 0f, 360f, false, tl, Size(d, d), style = Stroke(lw))
            drawArc(color, -90f, 360f * maxOf(shown.value, 0.001f), false, tl, Size(d, d), style = Stroke(lw, cap = StrokeCap.Round))
            val b = 1.5.dp.toPx()
            drawCircle(AppColors.outline, (d + lw) / 2 - b / 2, style = Stroke(b))
            drawCircle(AppColors.outline, (d - lw) / 2 + b / 2, style = Stroke(b))
        }
        Text("${(progress * 100).roundToInt()} %", fontSize = (size.value * 0.2f).sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
    }
}

/** Balken je Farbe (z. B. Pisten je Schwierigkeit: 31/40) mit Legende darunter. */
data class ColorBarItem(val id: String, val done: Int, val total: Int, val color: Color)

@Composable
fun ColorBars(items: List<ColorBarItem>) {
    val list = items.filter { it.total > 0 }
    val total = maxOf(1, list.sumOf { it.total })
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Row(Modifier.fillMaxWidth().height(10.dp), horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            for (item in list) {
                Box(Modifier.weight(item.total.toFloat() / total).height(10.dp).background(item.color.copy(alpha = 0.18f), CircleShape)) {
                    Box(Modifier.fillMaxWidth(item.done.toFloat() / maxOf(item.total, 1)).height(10.dp).background(item.color, CircleShape))
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            for (item in list) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                PisteDot(item.color, 9.dp)
                Text("${item.done}/${item.total}", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
            }
        }
    }
}

/** Farbpunkt für Pisten mit hellem Rand. */
@Composable
fun PisteDot(color: Color, size: Dp = 10.dp) {
    Box(Modifier.size(size).background(color, CircleShape).border(1.5.dp, Color.White, CircleShape))
}

/** Pistennummer auf ihrer Farbe, klein für Zeilen und Listen. [isClosed]: heute zu, durchgestrichen und blass. */
@Composable
fun PisteNumber(ref: String, difficulty: com.greg.skitracker.core.domain.PisteDifficulty, isClosed: Boolean = false) {
    val shape = RoundedCornerShape(8.dp)
    Box(
        Modifier.defaultMinSize(minWidth = 34.dp, minHeight = 26.dp)
            .background(if (isClosed) AppColors.field else difficulty.color, shape)
            .border(1.5.dp, if (isClosed) AppColors.stroke else AppColors.outline, shape).padding(horizontal = Spacing.s)
            .semantics { if (isClosed) contentDescription = "$ref, heute geschlossen" },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            ref, fontSize = 13.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1,
            color = if (isClosed) AppColors.textSecondary else AppColors.onFill(difficulty.color),
            textDecoration = if (isClosed) androidx.compose.ui.text.style.TextDecoration.LineThrough else null,
        )
    }
}

/** Sticker-Chip in Mint, Kobalt oder Violett („+16 %“, „neu“, „Bestwert“). */
@Composable
fun StickerChip(text: String, icon: ImageVector? = null, fill: Color = AppColors.marker) {
    Row(
        Modifier.padding(end = 2.dp, bottom = 2.dp).height(26.dp).sticker(CircleShape, fill, offset = 2.dp).padding(horizontal = Spacing.s + 2.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        val tint = AppColors.onFill(fill)
        icon?.let { Icon(it, null, tint = tint, modifier = Modifier.size(11.dp)) }
        Text(text, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = tint)
    }
}

/** Große Überschrift eines Bildschirms, ohne Strich und ohne Symbol. */
@Composable
fun ScreenTitle(title: String, modifier: Modifier = Modifier, subtitle: String? = null) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
        Text(title, style = AppText.display, color = AppColors.textPrimary)
        subtitle?.let { Text(it, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary) }
    }
}

/** Kopf eines Haupt-Tabs auf eisblauem Feld bis unter die Statusleiste: Überschrift, rechts Knöpfe, darunter die Unter-Tabs. */
@Composable
fun <T> TabHeader(
    title: String, page: T, pages: List<TabOption<T>>, onPage: (T) -> Unit,
    subtitle: String? = null,
    trailing: @Composable RowScope.() -> Unit = {},
) {
    Column(
        Modifier.padding(bottom = Spacing.xs).background(AppColors.sky(AppColors.band))
            .drawBehind { drawRect(AppColors.outline, Offset(0f, size.height - Sticker.border.toPx()), Size(size.width, Sticker.border.toPx())) }
            .statusBarsPadding().padding(vertical = Spacing.s),
        verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Row(Modifier.padding(horizontal = Spacing.l), verticalAlignment = Alignment.Top) {
            ScreenTitle(title, Modifier.weight(1f), subtitle)
            trailing()
        }
        SegmentTabs(page, pages, onPage)
    }
}

/**
 * Stelle einer scrollbaren Seite, die auch dann zurückkommt, wenn der Inhalt erst nachlädt: Compose kürzt die gemerkte
 * Stelle auf die noch kurze Seite. Sobald sie lang genug ist, geht es dorthin zurück, außer man scrollt schon selbst.
 */
@Composable
fun rememberPageScroll(): ScrollState {
    val state = rememberScrollState()
    val target = remember(state) { state.value }
    LaunchedEffect(state) {
        if (target == 0) return@LaunchedEffect
        withTimeoutOrNull(PAGE_LOAD_MILLIS) {
            val touch = launch { state.interactionSource.interactions.first { it is DragInteraction.Start } }
            val restore = launch {
                // Vor dem ersten Layout ist `maxValue` noch Int.MAX_VALUE.
                snapshotFlow { state.maxValue }.first { it != Int.MAX_VALUE && it >= target }
                state.scrollTo(target)
            }
            select { touch.onJoin {}; restore.onJoin {} }
            touch.cancel(); restore.cancel()
        }
    }
    return state
}

private const val PAGE_LOAD_MILLIS = 5000L

/** Inhalt einer Unter-Seite: scrollbar, mit Abstand. [state] von außen, wenn die Stelle einen anderen Bildschirm überleben soll. */
@Composable
fun PageScroll(spacing: Dp = Spacing.l, state: ScrollState = rememberPageScroll(), content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxSize().verticalScroll(state)
            .padding(start = Spacing.l, end = Spacing.l, top = Spacing.s, bottom = Spacing.xxl),
        verticalArrangement = Arrangement.spacedBy(spacing), content = content,
    )
}

/** Kleine Auswahl in einer Kapsel; gewählt ist ein blaues Feld mit Tinte-Rand (wie `GroupPicker`). */
@Composable
fun <T> GroupPicker(selection: T, options: List<Pair<T, String>>, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val haptics = LocalHapticFeedback.current
    Row(modifier.fillMaxWidth().background(AppColors.gradient(AppColors.cobaltSoft), CircleShape).padding(4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for ((value, title) in options) {
            val selected = value == selection
            Box(
                Modifier.weight(1f).height(34.dp)
                    .then(if (selected) Modifier.background(AppColors.gradient(AppColors.cobalt), CircleShape).border(1.5.dp, AppColors.outline, CircleShape) else Modifier)
                    .clickable(remember { MutableInteractionSource() }, indication = null) {
                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove); onSelect(value)
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text(title, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = if (selected) AppColors.onAccent else AppColors.textSecondary, maxLines = 1)
            }
        }
    }
}

/** Handschriftliche Notiz (kursiv, leicht schief), z. B. „dein bester Tag!“. */
@Composable
fun SketchNote(text: String, modifier: Modifier = Modifier) {
    Text(
        text, modifier.rotate(-4f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.ink,
        fontStyle = androidx.compose.ui.text.font.FontStyle.Italic, fontFamily = androidx.compose.ui.text.font.FontFamily.Serif,
    )
}

/** Farbe aus „#RRGGBB“ (Crew-Karten speichern Farben so); ungültig → Kobalt. */
fun hexColor(hex: String): Color = runCatching {
    Color(android.graphics.Color.parseColor(if (hex.startsWith("#")) hex else "#$hex"))
}.getOrDefault(AppColors.cobalt)
