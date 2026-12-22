package com.greg.skitracker.designsystem

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import kotlin.math.cos
import kotlin.math.sin

private val pineLight = Color(0xFF3E8E62)

/**
 * Gezeichnete Alpenlandschaft (wie `AlpineScene.swift`): Himmel, Sonne, ferne Kette, zwei Gipfel mit Schnee- und
 * Schattenseite, optional Piste und Lift, Schneehügel und Tannen.
 */
@Composable
fun AlpineScene(modifier: Modifier = Modifier, showRun: Boolean = false, fadeToPage: Boolean = true, peaksTrailing: Boolean = false) {
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        fun p(x: Double, y: Double) = Offset((w * x).toFloat(), (h * y).toFloat())
        fun poly(vararg pts: Pair<Double, Double>) = Path().apply {
            pts.forEachIndexed { i, (x, y) -> val o = p(x, y); if (i == 0) moveTo(o.x, o.y) else lineTo(o.x, o.y) }
            close()
        }
        val ink = AppColors.ink
        val lw = 2f * density / 1.5f

        drawRect(Brush.verticalGradient(0f to AppColors.skyHigh, 0.5f to AppColors.skyLow, 0.72f to AppColors.haze, endY = h))

        // Sonne
        val sr = w * 0.08f
        val sc = Offset(w * 0.82f, h * 0.06f + sr)
        drawCircle(AppColors.sun, sr, sc)
        drawCircle(ink, sr, sc, style = Stroke(lw))
        for (k in 0 until 8) {
            val a = k * Math.PI / 4
            val r0 = sr * 2 * 0.62f
            val r1 = sr * 2 * 0.8f
            drawLine(ink, Offset(sc.x + (cos(a) * r0).toFloat(), sc.y + (sin(a) * r0).toFloat()), Offset(sc.x + (cos(a) * r1).toFloat(), sc.y + (sin(a) * r1).toFloat()), lw, StrokeCap.Round)
        }
        // Wolken
        for ((cx, cy, s) in listOf(Triple(0.16, 0.16, 1.0), Triple(0.82, 0.10, 0.8), Triple(0.66, 0.30, 0.55))) {
            val unit = (w * 0.07 * s).toFloat()
            val x = (w * cx).toFloat()
            val y = (h * cy).toFloat()
            drawPath(Path().apply { addRoundRect(RoundRect(Rect(x - unit * 1.6f, y, x + unit * 1.6f, y + unit * 0.8f), CornerRadius(unit * 0.4f))) }, Color.White)
            drawCircle(Color.White, unit * 0.65f, Offset(x - unit * 0.35f, y + unit * 0.1f))
            drawCircle(Color.White, unit * 0.75f, Offset(x + unit * 0.65f, y - unit * 0.1f))
        }
        // Ferne Kette
        drawPath(
            poly(0.0 to 0.60, 0.10 to 0.47, 0.19 to 0.55, 0.30 to 0.40, 0.42 to 0.54, 0.50 to 0.48, 0.70 to 0.56, 0.80 to 0.44, 0.90 to 0.52, 1.0 to 0.45, 1.0 to 1.0, 0.0 to 1.0),
            AppColors.farRange,
        )

        fun DrawScope.peaks() {
            fun peak(top: Pair<Double, Double>, left: Double, right: Double, base: Double) {
                val mid = top.first + (right - left) * 0.04
                drawPath(poly(left to base, top, mid to base), AppColors.snow)
                drawPath(poly(top, right to base, mid to base), Brush.linearGradient(listOf(AppColors.rockLight, AppColors.rock, AppColors.rockDark), p(top.first, top.second), p(right, base)))
                val outline = Path().apply { p(left, base).let { moveTo(it.x, it.y) }; p(top.first, top.second).let { lineTo(it.x, it.y) }; p(right, base).let { lineTo(it.x, it.y) } }
                drawPath(outline, ink, style = Stroke(lw, join = StrokeJoin.Round))
                val span = right - top.first
                val height = base - top.second
                drawPath(
                    poly(top, top.first + span * 0.22 to top.second + height * 0.30, top.first + span * 0.12 to top.second + height * 0.27,
                        top.first + span * 0.08 to top.second + height * 0.42, mid to top.second + height * 0.30),
                    AppColors.snowShade,
                )
                for ((f, len) in listOf(0.35 to 0.30, 0.6 to 0.22)) {
                    val x0 = top.first - (top.first - left) * f * 0.5
                    val y0 = top.second + height * f * 0.5
                    drawPath(poly(x0 to y0, x0 - span * 0.05 to y0 + height * len, x0 + span * 0.015 to y0 + height * len * 0.8), AppColors.snowShade.copy(alpha = 0.9f))
                }
            }
            peak(0.25 to 0.33, 0.02, 0.46, 0.72)
            peak(0.60 to 0.13, 0.30, 0.92, 0.74)
            if (showRun) {
                val run = Path().apply {
                    p(0.60, 0.24).let { moveTo(it.x, it.y) }
                    fun c(a: Offset, b: Offset, e: Offset) = cubicTo(a.x, a.y, b.x, b.y, e.x, e.y)
                    c(p(0.58, 0.32), p(0.44, 0.38), p(0.50, 0.45))
                    c(p(0.56, 0.52), p(0.66, 0.55), p(0.60, 0.62))
                    c(p(0.54, 0.70), p(0.42, 0.80), p(0.48, 0.90))
                }
                drawPath(run, ink, style = Stroke(7f * density / 1.5f, cap = StrokeCap.Round))
                drawPath(run, AppColors.marker, style = Stroke(4f * density / 1.5f, cap = StrokeCap.Round))
                val alt = Path().apply {
                    p(0.66, 0.36).let { moveTo(it.x, it.y) }
                    fun c(a: Offset, b: Offset, e: Offset) = cubicTo(a.x, a.y, b.x, b.y, e.x, e.y)
                    c(p(0.74, 0.44), p(0.64, 0.54), p(0.72, 0.62))
                    c(p(0.78, 0.70), p(0.70, 0.80), p(0.66, 0.88))
                }
                drawPath(alt, ink, style = Stroke(2.5f * density / 1.5f, cap = StrokeCap.Round, pathEffect = PathEffect.dashPathEffect(floatArrayOf(3f * density, 6f * density))))
                val a = p(0.30, 0.86)
                val b = p(0.57, 0.30)
                drawLine(AppColors.lift, a, b, lw)
                var t = 0.15f
                while (t <= 0.85f) {
                    val x = a.x + (b.x - a.x) * t
                    val y = a.y + (b.y - a.y) * t
                    drawLine(AppColors.textSecondary, Offset(x, y), Offset(x, y + h * 0.05f), lw * 0.75f)
                    t += 0.23f
                }
                for ((pt, color) in listOf(a to AppColors.marker, b to AppColors.marker, p(0.60, 0.24) to AppColors.cobalt)) {
                    drawCircle(color, 5f * density / 1.5f, pt)
                    drawCircle(ink, 5f * density / 1.5f, pt, style = Stroke(lw))
                }
            }
        }
        if (peaksTrailing) {
            translate(w * 0.34f, h * 0.06f) { scale(0.7f, 0.92f, Offset.Zero) { peaks() } }
        } else peaks()

        // Schneehügel vorne
        fun hill(y0: Double, mid: Double, end: Double, c1: Double, c2: Double) = Path().apply {
            p(0.0, y0).let { moveTo(it.x, it.y) }
            p(0.25, c1).let { cc -> p(0.55, mid).let { quadraticTo(cc.x, cc.y, it.x, it.y) } }
            p(0.80, c2).let { cc -> p(1.0, end).let { quadraticTo(cc.x, cc.y, it.x, it.y) } }
            lineTo(w, h); lineTo(0f, h); close()
        }
        val shade = hill(0.76, 0.74, 0.78, 0.66, 0.70)
        drawPath(shade, AppColors.snowShade)
        drawPath(shade, ink, style = Stroke(lw))
        drawPath(hill(0.80, 0.78, 0.82, 0.70, 0.74), AppColors.snow)

        // Tannen
        fun tree(x: Double, base: Double, s: Double) {
            val th = (h * 0.15 * s).toFloat()
            val tw = th * 0.62f
            val bx = (w * x).toFloat()
            val by = (h * base).toFloat()
            for (i in 0 until 3) {
                val top = by - th * (1 - i * 0.28f) - th * 0.05f
                val bottom = by - th * (2 - i) * 0.22f
                val half = tw / 2 * (1 - (2 - i) * 0.18f)
                drawPath(Path().apply { moveTo(bx, top); lineTo(bx + half, bottom); lineTo(bx, bottom); close() }, AppColors.pine)
                drawPath(Path().apply { moveTo(bx, top); lineTo(bx - half, bottom); lineTo(bx, bottom); close() }, pineLight)
            }
            drawRect(AppColors.pine, Offset(bx - tw * 0.05f, by - th * 0.04f), Size(tw * 0.1f, th * 0.08f))
        }
        for ((x, base, s) in listOf(Triple(0.05, 0.84, 1.0), Triple(0.12, 0.80, 0.75), Triple(0.17, 0.86, 0.9), Triple(0.86, 0.86, 1.05), Triple(0.93, 0.82, 0.8), Triple(0.79, 0.83, 0.6))) {
            tree(x, base, s)
        }
        if (fadeToPage) {
            drawRect(Brush.verticalGradient(listOf(AppColors.page.copy(alpha = 0f), AppColors.page), startY = h * 0.86f, endY = h), Offset(0f, h * 0.86f), Size(w, h * 0.14f))
        }
    }
}
