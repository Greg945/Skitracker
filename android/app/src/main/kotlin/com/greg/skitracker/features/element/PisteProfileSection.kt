package com.greg.skitracker.features.element

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Dot
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import kotlin.math.ceil
import kotlin.math.roundToInt

private fun percent(v: Double) = "${v.roundToInt()} %"

val PisteProfile.Steepness.color: Color
    get() = when (this) {
        PisteProfile.Steepness.EASY -> AppColors.pisteBlue
        PisteProfile.Steepness.MEDIUM -> AppColors.pisteRed
        PisteProfile.Steepness.STEEP -> AppColors.pisteBlack
    }

val PisteProfile.Steepness.title: String
    get() = when (this) {
        PisteProfile.Steepness.EASY -> "bis 25 %"
        PisteProfile.Steepness.MEDIUM -> "bis 40 %"
        PisteProfile.Steepness.STEEP -> "steiler"
    }

/**
 * Höhenprofil im Pistenblatt: Linie nach Steilheit gefärbt, steilstes Stück, Flachstück (wie `PisteProfileSection.swift`).
 * Antippen oder Ziehen zeigt eine Stelle; [onMarker] gibt sie an die Karte weiter.
 */
@Composable
fun PisteProfileSection(profiles: List<PisteProfile>, onMarker: (GeoPoint?) -> Unit) {
    var part by remember(profiles) { mutableIntStateOf(0) }
    var selection by remember(profiles, part) { mutableStateOf<PisteProfile.Sample?>(null) }
    val profile = profiles.getOrNull(part) ?: return
    LaunchedEffect(selection) { onMarker(selection?.coordinate) }
    DisposableEffect(Unit) { onDispose { onMarker(null) } }
    AppCard {
        SectionTitle("Höhenprofil")
        if (profiles.size > 1) {
            GroupPicker(part, profiles.indices.map { it to if (it == 0) "Längste" else "Teil ${it + 1}" }, { part = it })
        }
        // Steht fest über dem Diagramm, damit der Finger nichts verdeckt.
        val s = selection
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                when {
                    s == null -> "${Format.altitude(profile.top)} → ${Format.altitude(profile.bottom)}"
                    s.gradient < -1 -> "${percent(-s.gradient)} bergauf"
                    else -> percent(maxOf(0.0, s.gradient))
                },
                Modifier.weight(1f), style = AppText.metricSmall, color = AppColors.textPrimary, maxLines = 1,
            )
            Text(
                if (s == null) "Ø ${percent(profile.gradient)} · ${Format.distance(profile.length)}" else "${Format.altitude(s.altitude)} · nach ${Format.distance(s.distance)}",
                fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1,
            )
        }
        PisteProfileChart(profile, selection) { selection = it }
        // Wie viel der Strecke wie steil ist, zugleich die Legende der Farben.
        val shares = remember(profile) { profile.shares }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            for (level in PisteProfile.Steepness.entries) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                    Dot(level.color)
                    Text("${level.title}: ${percent((shares[level] ?: 0.0) * 100)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Fact("Steilstes Stück", percent(profile.steepest), "auf 100 m, bei ${Format.distance(profile.steepestAt)}", Modifier.weight(1f))
            val flat = profile.flat
            if (flat != null) Fact("Flachstück", Format.distance(flat.endInclusive - flat.start), "ab ${Format.distance(flat.start)}, Schwung mitnehmen", Modifier.weight(1f))
            else Fact("Flachstück", "keins", "über 120 m Länge", Modifier.weight(1f))
        }
        if (profiles.size > 1) {
            Text(
                "Diese Piste hat mehrere Stränge. „Längste“ ist die längste durchgehende Abfahrt, die anderen sind Varianten oder getrennte Stücke.",
                fontSize = 12.sp, color = AppColors.textTertiary,
            )
        }
    }
}

@Composable
private fun Fact(title: String, value: String, detail: String, modifier: Modifier) {
    Column(modifier) {
        Text(title, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        Text(value, style = AppText.metricSmall, color = AppColors.textPrimary)
        Text(detail, fontSize = 12.sp, color = AppColors.textTertiary)
    }
}

/** Runder Abstand der Skalenstriche, damit höchstens etwa vier davon stehen. */
private fun tickStep(range: Double): Double {
    val options = listOf(50.0, 100.0, 200.0, 250.0, 500.0, 1000.0, 2000.0, 2500.0, 5000.0)
    return options.firstOrNull { range / it <= 4.5 } ?: options.last()
}

@Composable
private fun PisteProfileChart(profile: PisteProfile, selection: PisteProfile.Sample?, onSelect: (PisteProfile.Sample?) -> Unit) {
    val haptics = LocalHapticFeedback.current
    val measurer = rememberTextMeasurer()
    val label = TextStyle(fontSize = 11.sp, color = AppColors.textTertiary)
    val total = maxOf(profile.length, 1.0)
    // Mindestens 150 m hoch, sonst sieht ein flacher Ziehweg wie ein Steilhang aus.
    val (lo, hi) = remember(profile) {
        val min = profile.samples.minOf { it.altitude } - 20
        val max = profile.samples.maxOf { it.altitude } + 20
        val missing = maxOf(0.0, 150 - (max - min)) / 2
        min - missing to max + missing
    }
    val level = selection?.let { PisteProfile.Steepness.of(it.gradient) }
    LaunchedEffect(level) { if (level != null) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
    val left = 38.dp
    fun Modifier.selects() = this
        .pointerInput(profile) { detectTapGestures { onSelect(profile.nearest(((it.x - left.toPx()) / (size.width - left.toPx())).toDouble() * total)) } }
        .pointerInput(profile) { detectHorizontalDragGestures { change, _ -> onSelect(profile.nearest(((change.position.x - left.toPx()) / (size.width - left.toPx())).toDouble() * total)) } }
    Canvas(
        Modifier.fillMaxWidth().height(180.dp).selects().semantics {
            contentDescription = "Höhenprofil der Piste. Von ${profile.top.toInt()} auf ${profile.bottom.toInt()} Meter, im Schnitt ${profile.gradient.toInt()} Prozent, am steilsten ${profile.steepest.toInt()} Prozent"
        },
    ) {
        val x0 = left.toPx()
        val bottom = size.height - 18.dp.toPx()
        fun x(d: Double) = x0 + (d / total * (size.width - x0)).toFloat()
        fun y(a: Double) = ((hi - a) / (hi - lo) * bottom).toFloat()
        fun pt(s: PisteProfile.Sample) = Offset(x(s.distance), y(s.altitude))
        // Skala
        val stepY = tickStep(hi - lo)
        var a = ceil(lo / stepY) * stepY
        while (a <= hi) {
            drawLine(AppColors.stroke, Offset(x0, y(a)), Offset(size.width, y(a)), 1.dp.toPx())
            val text = measurer.measure("${a.toInt()}", label)
            drawText(text, topLeft = Offset(x0 - text.size.width - 5.dp.toPx(), (y(a) - text.size.height / 2f).coerceIn(0f, bottom - text.size.height)))
            a += stepY
        }
        val stepX = tickStep(total)
        var d = 0.0
        while (d <= total) {
            val text = measurer.measure(Format.distance(d), label)
            drawText(text, topLeft = Offset((x(d) - text.size.width / 2f).coerceIn(x0, size.width - text.size.width), bottom + 3.dp.toPx()))
            d += stepX
        }
        // Fläche, darüber die Linie in Stücken gleicher Steilheit
        val samples = profile.samples
        val area = Path().apply {
            moveTo(x(0.0), bottom)
            for (s in samples) lineTo(x(s.distance), y(s.altitude))
            lineTo(x(samples.last().distance), bottom)
            close()
        }
        drawPath(area, AppColors.snowShade.copy(alpha = 0.6f))
        var i = 0
        while (i < samples.lastIndex) {
            val steepness = PisteProfile.Steepness.of(samples[i].gradient)
            val path = Path().apply { moveTo(pt(samples[i]).x, pt(samples[i]).y) }
            do {
                i++
                path.lineTo(pt(samples[i]).x, pt(samples[i]).y)
            } while (i < samples.lastIndex && PisteProfile.Steepness.of(samples[i].gradient) == steepness)
            drawPath(path, steepness.color, style = Stroke(4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
        profile.nearest(profile.steepestAt)?.let {
            drawCircle(AppColors.marker, 5.dp.toPx(), pt(it))
            drawCircle(AppColors.ink, 5.dp.toPx(), pt(it), style = Stroke(1.5.dp.toPx()))
        }
        selection?.let {
            val p = pt(it)
            drawLine(AppColors.ink, Offset(p.x, 0f), Offset(p.x, bottom), 1.5.dp.toPx())
            drawCircle(AppColors.cobalt, 6.dp.toPx(), p)
            drawCircle(Color.White, 6.dp.toPx(), p, style = Stroke(2.dp.toPx()))
        }
    }
}
