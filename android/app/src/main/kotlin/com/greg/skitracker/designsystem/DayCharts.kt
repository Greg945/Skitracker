package com.greg.skitracker.designsystem

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.CallMade
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.Gesture
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.SouthEast
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Workspaces
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment

/** Farbe einer Abfahrt: Piste (blau/rot/schwarz), sonst Gletscherblau. */
fun runColor(run: Segment, resort: Resort?): Color =
    run.primaryKey?.let { resort?.pisteForGroup(it) }?.difficulty?.color ?: AppColors.queue

/**
 * Ein Balken je Abfahrt (wie `RunsBarChart`): Höhe = Höhenmeter, Farbe = Piste. Antippen wählt eine Fahrt, nochmal
 * antippen öffnet sie. Darunter die Legende mit Anzahl je Farbe und „18 Fahrten auf 11 Pisten“.
 */
@Composable
fun RunsBarChart(
    runs: List<Segment>, resort: Resort?, selected: Int?, onSelect: (Int?) -> Unit,
    title: String = "Heutige Fahrten", onOpen: ((Int) -> Unit)? = null,
) {
    val haptics = LocalHapticFeedback.current
    val maxDescent = maxOf(runs.maxOfOrNull { it.descent } ?: 1.0, 1.0)
    val pisteCount = runs.mapNotNull { it.primaryKey }.toSet().size
    Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(title, style = AppText.eyebrow, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            Text(Format.rides(runs.size, pisteCount), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
        }
        Row(Modifier.fillMaxWidth().height(104.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(if (runs.size > 24) 2.dp else 4.dp)) {
            runs.forEachIndexed { i, run ->
                val isSel = selected == i
                val shape = RoundedCornerShape(4.dp)
                Box(
                    Modifier.weight(1f, fill = false).widthIn(max = 72.dp).fillMaxWidth().height(maxOf(10.0, 96 * run.descent / maxDescent).dp * (if (isSel) 1.06f else 1f))
                        .alpha(if (selected == null || isSel) 1f else 0.45f)
                        .pressable {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            if (isSel) { onSelect(null); onOpen?.invoke(i) } else onSelect(i)
                        }
                        .background(runColor(run, resort), shape)
                        .then(if (isSel) Modifier.border(3.dp, AppColors.marker, shape).padding(3.dp).border(1.5.dp, AppColors.ink, shape) else Modifier),
                )
            }
        }
        val sel = selected?.takeIf { it in runs.indices }
        if (sel != null) {
            val run = runs[sel]
            Row(
                Modifier.fillMaxWidth().pressable { onOpen?.invoke(sel) }.background(AppColors.field, RoundedCornerShape(Radius.s)).padding(Spacing.s),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
            ) {
                Box(Modifier.size(34.dp).background(AppColors.marker, CircleShape).border(1.5.dp, AppColors.outline, CircleShape), contentAlignment = Alignment.Center) {
                    Text("${sel + 1}", fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.ink)
                }
                Column(Modifier.weight(1f)) {
                    Text(run.primaryKey?.let { resort?.titleForGroup(it) } ?: "Abfahrt ${sel + 1}", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                    Text("${Format.altitude(run.descent)} · ${Format.duration(run.duration)} · ${Format.speed(run.maxSpeed)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                }
                if (onOpen != null) Icon(Icons.AutoMirrored.Filled.CallMade, null, tint = AppColors.textPrimary, modifier = Modifier.size(14.dp))
            }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                for ((color, label, n) in legend(runs, resort)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        PisteDot(color, 9.dp)
                        Text("$label $n", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
                    }
                }
            }
        }
    }
}

private fun legend(runs: List<Segment>, resort: Resort?): List<Triple<Color, String, Int>> {
    val out = ArrayList<Triple<Color, String, Int>>()
    val groups = listOf(PisteCollection.Level.BLUE to "Blau", PisteCollection.Level.RED to "Rot", PisteCollection.Level.BLACK to "Schwarz", PisteCollection.Level.ROUTE to "Route")
    val colors = mapOf(PisteCollection.Level.BLUE to AppColors.pisteBlue, PisteCollection.Level.RED to AppColors.pisteRed, PisteCollection.Level.BLACK to AppColors.pisteBlack, PisteCollection.Level.ROUTE to AppColors.pisteOrange)
    for ((level, title) in groups) {
        val n = runs.count { r -> r.primaryKey?.let { resort?.pisteForGroup(it) }?.difficulty?.let { PisteCollection.Level.of(it) } == level }
        if (n > 0) out += Triple(colors.getValue(level), title, n)
    }
    // Ohne Auswertung (`matches == null`, z. B. die laufende Abfahrt) ist die Piste offen, nicht „abseits“.
    val other = runs.count { it.matches != null } - out.sumOf { it.third }
    if (other > 0) out += Triple(AppColors.queue, "Abseits", other)
    return out
}

/** Die Kennzahlen eines Tages als Kacheln, jede mit eigener kleiner Grafik (wie `DayTiles`). */
@Composable
fun DayTiles(segments: List<Segment>, distance: Double, descent: Double, maxSpeed: Double?, columns: Int = 3, onOpenRuns: (() -> Unit)? = null) {
    val summary = DaySummary(segments)
    val runs = summary.runs
    val cumulative = runs.runningFold(0.0) { acc, r -> acc + r.distance }
    val fastest = runs.indices.maxByOrNull { runs[it].maxSpeed }
    val time = summary.time(SegmentKind.RUN) + summary.time(SegmentKind.LIFT) + summary.time(SegmentKind.QUEUE) + summary.time(SegmentKind.PAUSE)
    TileGrid(
        columns,
        listOf(
            { m -> StatTile("Bergab", Format.altitude(descent), m, icon = Icons.Filled.SouthEast, fill = AppColors.violetSoft, chart = if (runs.size > 1) MiniChart.Bars(runs.map { it.descent }, runs.indices.maxByOrNull { runs[it].descent }) else null) },
            { m -> StatTile("Strecke", Format.distance(distance), m, icon = Icons.Filled.Gesture, chart = if (cumulative.size > 2) MiniChart.Line(cumulative) else null) },
            { m -> StatTile("Abfahrten", "${runs.size}", m, icon = Icons.Filled.DownhillSkiing, fill = AppColors.violetSoft, chart = MiniChart.Dots(runs.size, maxOf(runs.size, 10)), onClick = onOpenRuns) },
            { m ->
                StatTile(
                    "Zeit", Format.hoursMinutes(time), m, icon = Icons.Filled.Schedule,
                    chart = MiniChart.Split(
                        listOf(summary.time(SegmentKind.RUN), summary.time(SegmentKind.LIFT), summary.time(SegmentKind.QUEUE) + summary.time(SegmentKind.PAUSE)),
                        listOf(AppColors.run, AppColors.lift, AppColors.pause),
                    ),
                )
            },
            { m ->
                StatTile(
                    "Spitze", Format.speed(maxSpeed), m, icon = Icons.Filled.Speed, tint = AppColors.cobaltDeep,
                    chart = if (runs.size > 1) MiniChart.Line(runs.map { it.maxSpeed * 3.6 }, markMax = true) else null,
                    detail = fastest?.let { "in Abfahrt ${it + 1}" },
                )
            },
            { m -> StatTile("Lifte", "${summary.lifts.size}", m, icon = Icons.Filled.Workspaces, tint = AppColors.lift, chart = if (summary.lifts.size > 1) MiniChart.Bars(summary.lifts.map { it.ascent }) else null) },
        ),
    )
}
