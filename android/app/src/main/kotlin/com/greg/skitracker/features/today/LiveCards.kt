package com.greg.skitracker.features.today

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.core.analysis.LiveTechnique
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Dot
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.title
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/** Großes Tempo mit Höchstwert (wie `SpeedReadout.swift`). */
@Composable
fun SpeedReadout(speed: Double, maxSpeed: Double, compact: Boolean = false) {
    // Im Lift und in der Pause: eine Zeile, denn dort zählt die letzte Abfahrt mehr als das Tempo (iOS 4.46)
    if (compact) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Text("${(speed * 3.6).roundToInt()} km/h", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            Text("Max", fontSize = 13.sp, color = AppColors.textSecondary)
            Text(Format.speed(maxSpeed), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.record)
        }
        return
    }
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Text("${(speed * 3.6).roundToInt()}", fontSize = 64.sp, fontWeight = FontWeight.Light, fontStyle = FontStyle.Italic, color = AppColors.textPrimary)
        Text("km/h", style = MaterialTheme.typography.titleMedium, fontStyle = FontStyle.Italic, color = AppColors.textSecondary, modifier = Modifier.padding(bottom = 12.dp))
        Spacer(Modifier.weight(1f))
        Column(horizontalAlignment = Alignment.End, modifier = Modifier.padding(bottom = 10.dp)) {
            Text("Max", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
            Text(Format.speed(maxSpeed), style = MaterialTheme.typography.titleMedium, color = AppColors.record)
        }
    }
}

/** Kasten mit hellem Grund innerhalb einer Karte. */
@Composable
fun InsetPanel(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.m)).background(AppColors.gradient(AppColors.surface)).padding(Spacing.m)) { content() }
}

/** Technik live: Aufkantwinkel (Neigungsanzeige), G-Kraft, Tageswerte (wie `LiveTechniqueCard.swift`). */
@Composable
fun LiveTechniqueCard(t: LiveTechnique, now: Double, bodyTurnRatio: Double = 1.0) {
    val current = t.isCurrent()
    InsetPanel {
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("TECHNIK", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
                Spacer(Modifier.width(Spacing.s))
                // Live-Werte sind eine Schätzung aus der Drehung des Handys; maßgeblich ist die Abfahrtsansicht.
                Text(
                    if (bodyTurnRatio > 1.01) "Schätzung (live), angeglichen ×${Format.decimal(bodyTurnRatio, 1)}" else "Schätzung (live)",
                    style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary,
                )
                Spacer(Modifier.weight(1f))
                val jumpTime = t.lastJumpTime
                val air = t.lastJumpAirtime
                if (jumpTime != null && air != null && now - jumpTime < 8) {
                    Text(
                        Format.jump(air), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = AppColors.record,
                        modifier = Modifier.clip(RoundedCornerShape(50)).background(AppColors.record.copy(alpha = 0.16f)).padding(horizontal = Spacing.s, vertical = Spacing.xs),
                    )
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
                LeanIndicator(if (current) t.currentLean else null)
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                    val lean = if (current) t.currentLean else null
                    Text(lean?.let { "${abs(it).roundToInt()}°" } ?: "–", fontSize = 34.sp, fontWeight = FontWeight.Light, color = AppColors.textPrimary)
                    Text(
                        if (!current) "Misst in der Abfahrt" else when {
                            lean == null -> "–"
                            lean > 2 -> "Linkskurve"
                            lean < -2 -> "Rechtskurve"
                            else -> "Geradeaus"
                        },
                        style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
                    )
                    Text("G-Kraft ${if (current) t.currentG?.let { Format.decimal(it, 1) + " g" } ?: "–" else "–"} · Radius ${if (current) t.currentRadius?.let { "${it.roundToInt()} m" } ?: "–" else "–"}", fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                }
            }
            Row {
                MiniStat("Max. Winkel", if (t.hasData) "${t.maxLean.roundToInt()}°" else "–", Modifier.weight(1f))
                MiniStat("Kurven", "${t.turns}", Modifier.weight(1f))
                MiniStat("Sprünge", if (t.jumps == 0) "0" else "${t.jumps} · ${Format.decimal(t.longestAirtime, 1)} s", Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun MiniStat(label: String, value: String, modifier: Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
        Text(label, style = MaterialTheme.typography.labelSmall, color = AppColors.textSecondary)
    }
}

/** Halbkreis mit Zeiger: positiver Winkel = nach links gekippt (Linkskurve). */
@Composable
private fun LeanIndicator(lean: Double?) {
    Canvas(Modifier.size(width = 110.dp, height = 64.dp)) {
        val r = size.height - 6.dp.toPx()
        val center = Offset(size.width / 2, size.height - 3.dp.toPx())
        drawArc(
            AppColors.snowShade, 180f, 180f, false,
            topLeft = Offset(center.x - r, center.y - r), size = androidx.compose.ui.geometry.Size(2 * r, 2 * r),
            style = androidx.compose.ui.graphics.drawscope.Stroke(5.dp.toPx(), cap = StrokeCap.Round),
        )
        val angle = Math.toRadians(-90.0 - (lean ?: 0.0).coerceIn(-70.0, 70.0))
        val end = Offset(center.x + (r * cos(angle)).toFloat(), center.y + (r * sin(angle)).toFloat())
        drawLine(if (lean == null) AppColors.pause else AppColors.accent, center, end, strokeWidth = 4.dp.toPx(), cap = StrokeCap.Round)
        drawCircle(AppColors.textPrimary, 5.dp.toPx(), center)
    }
}

/** Liste der Abschnitte (neueste zuerst), mit Piste bzw. Lift wenn bekannt. */
@Composable
fun SegmentRows(segments: List<Segment>, resort: Resort?, onClick: ((Int) -> Unit)? = null, limit: Int = Int.MAX_VALUE) {
    val shown = segments.withIndex().filter { it.value.kind == SegmentKind.RUN || it.value.kind == SegmentKind.LIFT }.reversed().take(limit)
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        for ((i, s) in shown) {
            val name = s.primaryKey?.let { key -> resort?.titleForGroup(key) } ?: s.kind.title
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.s))
                    .let { m -> if (onClick != null) m.clickable { onClick(i) } else m }
                    .padding(vertical = Spacing.xs),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.s),
            ) {
                Dot(s.kind.color)
                Column(Modifier.weight(1f)) {
                    Text(name, fontWeight = FontWeight.Medium, color = AppColors.textPrimary, maxLines = 1)
                    Text(
                        "${Format.time(s.start)} · ${Format.duration(s.duration)}" +
                            if (s.kind == SegmentKind.RUN) " · ${Format.altitude(s.descent)} bergab" else " · ${Format.altitude(s.ascent)} bergauf",
                        style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
                    )
                }
                if (s.kind == SegmentKind.RUN) Text(Format.speed(s.maxSpeed), style = MaterialTheme.typography.bodyMedium, color = AppColors.textPrimary)
                Spacer(Modifier.width(Spacing.xs))
            }
        }
    }
}
