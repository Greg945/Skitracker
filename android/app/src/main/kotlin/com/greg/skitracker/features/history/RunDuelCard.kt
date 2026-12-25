package com.greg.skitracker.features.history

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.TrendingDown
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.core.analysis.RunDuel
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

private fun signed(v: Double): String { val r = v.roundToInt(); return (if (r > 0) "+" else if (r < 0) "−" else "") + "${abs(r)} s" }
private fun seconds(v: Double) = "${abs(v).roundToInt()} s"

/** „Wo die Zeit blieb“ (wie `RunDuelCard.swift`): diese Abfahrt gegen die beste andere auf derselben Piste. Zugeklappt. */
@Composable
fun RunDuelCard(duel: RunDuel, otherDate: Double) {
    var open by rememberSaveable { mutableStateOf(false) }
    var speedMode by rememberSaveable { mutableStateOf(false) }
    var selected by remember { mutableIntStateOf(-1) }
    AppCard {
        Row(Modifier.fillMaxWidth().pressable { open = !open }, verticalAlignment = Alignment.CenterVertically) {
            Text("Wo die Zeit blieb", style = AppText.title, color = AppColors.textPrimary, modifier = Modifier.weight(1f))
            Text(signed(duel.gap), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
            Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = AppColors.textTertiary)
        }
        if (!open) return@AppCard
        GroupPicker(speedMode, listOf(false to "Abstand", true to "Tempo"), { speedMode = it })
        val s = duel.samples.getOrNull(selected) ?: duel.samples.last()
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            if (!speedMode) Text(signed(s.gap), fontSize = 22.sp, fontWeight = FontWeight.ExtraBold, color = if (s.gap <= 0) AppColors.markerInk else AppColors.textPrimary)
            else {
                Text(Format.speed(s.speed), fontSize = 19.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.cobalt)
                Text(Format.speed(s.otherSpeed), fontSize = 19.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textSecondary)
            }
            androidx.compose.foundation.layout.Spacer(Modifier.weight(1f))
            Text(if (selected < 0) "am Ende" else "nach ${Format.distance(s.distance)}", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
        }
        val n = duel.samples.size
        fun pick(x: Float, width: Float) { selected = ((x / width) * (n - 1)).roundToInt().coerceIn(0, n - 1) }
        Canvas(
            Modifier.fillMaxWidth().height(170.dp)
                .pointerInput(n) { detectTapGestures { pick(it.x, size.width.toFloat()) } }
                .pointerInput(n) { detectHorizontalDragGestures(onDragEnd = {}) { change, _ -> pick(change.position.x, size.width.toFloat()) } },
        ) {
            fun x(i: Int) = size.width * i / (n - 1).coerceAtLeast(1)
            fun line(values: List<Double>, lo: Double, hi: Double): Path {
                val range = (hi - lo).takeIf { it > 0 } ?: 1.0
                return Path().apply { values.forEachIndexed { i, v -> val y = (size.height * (1 - (v - lo) / range)).toFloat(); if (i == 0) moveTo(x(i), y) else lineTo(x(i), y) } }
            }
            if (!speedMode) {
                val values = duel.samples.map { it.gap }
                val lo = minOf(values.min(), 0.0) - 1; val hi = maxOf(values.max(), 0.0) + 1
                val zero = (size.height * (1 - (0 - lo) / (hi - lo))).toFloat()
                drawLine(AppColors.textTertiary, Offset(0f, zero), Offset(size.width, zero), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 8f)))
                drawPath(line(values, lo, hi), AppColors.cobalt, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round))
            } else {
                val all = duel.samples.flatMap { listOf(it.speed, it.otherSpeed) }
                val lo = 0.0; val hi = all.max() * 1.1
                drawPath(line(duel.samples.map { it.otherSpeed }, lo, hi), AppColors.textTertiary, style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 8f))))
                drawPath(line(duel.samples.map { it.speed }, lo, hi), AppColors.cobalt, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round))
            }
            if (selected >= 0) drawLine(AppColors.ink, Offset(x(selected), 0f), Offset(x(selected), size.height), 1.5.dp.toPx())
        }
        Row { Text("0 m", fontSize = 11.sp, color = AppColors.textTertiary, modifier = Modifier.weight(1f)); Text(Format.distance(duel.length), fontSize = 11.sp, color = AppColors.textTertiary) }
        fun span(st: RunDuel.Stretch) = "${Format.distance(st.from)} und ${Format.distance(st.to)}"
        val lines = buildList<Pair<String, ImageVector>> {
            duel.worst?.let { add("${seconds(it.change)} verloren zwischen ${span(it)}" to Icons.Filled.TrendingDown) }
            duel.best?.let { add("${seconds(it.change)} gewonnen zwischen ${span(it)}" to Icons.Filled.Speed) }
            if (duel.stopped >= 5 || duel.otherStopped >= 5) add("Gestanden: ${seconds(duel.stopped)}, damals ${seconds(duel.otherStopped)}" to Icons.Filled.Pause)
            val date = DateTimeFormatter.ofPattern("d. MMMM yyyy, HH:mm", Locale.forLanguageTag("de-AT")).format(Instant.ofEpochSecond(otherDate.toLong()).atZone(ZoneId.systemDefault()))
            add("Verglichen mit $date" to Icons.Filled.CalendarMonth)
        }
        for ((text, icon) in lines) Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = AppColors.textSecondary, modifier = Modifier.size(18.dp))
            Text(text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
        }
        Text("Beide Fahrten auf derselben Linie, ${Format.distance(duel.length)} gemeinsam. Mit GPS auf etwa 1 bis 2 s genau.", fontSize = 12.sp, color = AppColors.textTertiary)
    }
}
