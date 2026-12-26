package com.greg.skitracker.designsystem

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.greg.skitracker.core.analysis.DayRelief
import com.greg.skitracker.core.domain.SegmentKind

/**
 * Das Erkennungszeichen der App (wie `DayRelief.swift`): ein Skitag als Bergsilhouette. Mit dem Lift geht es hoch,
 * auf der Piste runter. Klein in jeder Tageszeile, groß im Tagesdetail. [onRed]: auf roter Tafel, Abfahrten weiß statt rot.
 */
@Composable
fun DayReliefView(samples: List<DayRelief.Sample>, modifier: Modifier = Modifier, lineWidth: Dp = 2.dp, filled: Boolean = true, alpha: Float = 1f, onRed: Boolean = false) {
    Canvas(modifier) {
        if (samples.size < 2) return@Canvas
        val lo = samples.minOf { it.altitude }
        val hi = samples.maxOf { it.altitude }
        val range = maxOf(hi - lo, 50.0)
        val lw = lineWidth.toPx()
        fun pt(s: DayRelief.Sample) = Offset((s.x * size.width).toFloat(), (lw + (1 - (s.altitude - lo) / range) * (size.height - lw * 2)).toFloat())
        if (filled) {
            val area = Path().apply {
                moveTo(pt(samples[0]).x, size.height)
                for (s in samples) pt(s).let { lineTo(it.x, it.y) }
                lineTo(pt(samples.last()).x, size.height)
                close()
            }
            drawPath(area, Brush.verticalGradient(if (onRed) listOf(Color.White.copy(alpha = 0.3f), Color.White.copy(alpha = 0.05f)) else listOf(AppColors.cobaltSoft, AppColors.cobaltSoft.copy(alpha = 0.2f))), alpha = alpha)
        }
        var i = 0
        while (i < samples.size - 1) {
            val kind = samples[i].kind
            val line = Path().apply { pt(samples[i]).let { moveTo(it.x, it.y) } }
            var j = i + 1
            while (j < samples.size) {
                pt(samples[j]).let { line.lineTo(it.x, it.y) }
                if (samples[j].kind != kind) break
                j++
            }
            val color = when (kind) { SegmentKind.RUN -> if (onRed) Color.White else AppColors.run; SegmentKind.LIFT -> AppColors.lift; else -> if (onRed) AppColors.marker else AppColors.quiet }
            drawPath(line, color, alpha = alpha, style = Stroke(lw, cap = StrokeCap.Round, join = StrokeJoin.Round))
            if (j >= samples.size) break
            i = minOf(j, samples.size - 1)
        }
    }
}
