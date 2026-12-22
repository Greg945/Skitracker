package com.greg.skitracker.designsystem

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

/**
 * Doodles: kleine handgezeichnete Skizzen im Stil eines Skizzenbuchs (wie `Doodles.swift`). Tinte-Striche mit runden
 * Enden, leicht schief, dahinter optional ein Marker-Klecks. Jede Unterseite hat ihr eigenes Motiv neben der Überschrift.
 */
enum class DoodleKind { SNOWFLAKE, GONDOLA, PEAK_FLAG, SUN, STAR, SKIS, GOGGLES, SNOWMAN, SQUIGGLE }

@Composable
fun Doodle(
    kind: DoodleKind, size: Dp = 44.dp, modifier: Modifier = Modifier, ink: Color = AppColors.ink,
    blob: Color? = AppColors.marker, tilt: Float = -6f,
) {
    Canvas(modifier.size(size).rotate(tilt)) { drawDoodle(kind, ink, blob) }
}

private fun DrawScope.drawDoodle(kind: DoodleKind, ink: Color, blob: Color?) {
    val w = size.width
    val h = size.height
    fun p(x: Double, y: Double) = Offset((w * x).toFloat(), (h * y).toFloat())
    val line = Stroke(width = max(1.6.dp.toPx(), w * 0.05f), cap = StrokeCap.Round, join = StrokeJoin.Round)
    fun stroke(path: Path) = drawPath(path, ink, style = line)
    fun path(build: Path.() -> Unit) = Path().apply(build)
    fun Path.to(o: Offset) = lineTo(o.x, o.y)
    fun Path.from(o: Offset) = moveTo(o.x, o.y)

    if (blob != null) {
        val c = p(0.54, 0.56)
        val b = path {
            for (k in 0..40) {
                val t = k / 40.0 * 2 * PI
                val r = 0.34 + 0.04 * sin(t * 3 + 1) + 0.03 * cos(t * 5)
                val pt = Offset(c.x + (cos(t) * w * r).toFloat(), c.y + (sin(t) * h * r * 0.9).toFloat())
                if (k == 0) from(pt) else to(pt)
            }
            close()
        }
        drawPath(b, blob)
    }

    when (kind) {
        DoodleKind.SNOWFLAKE -> {
            val c = p(0.5, 0.5)
            for (k in 0 until 6) {
                val a = k * PI / 3 + 0.1
                val arm = path {
                    from(c); to(Offset(c.x + (cos(a) * w * 0.42).toFloat(), c.y + (sin(a) * h * 0.42).toFloat()))
                    val mid = Offset(c.x + (cos(a) * w * 0.27).toFloat(), c.y + (sin(a) * h * 0.27).toFloat())
                    for (side in listOf(-1.0, 1.0)) {
                        from(mid); to(Offset(mid.x + (cos(a + side * 0.8) * w * 0.12).toFloat(), mid.y + (sin(a + side * 0.8) * h * 0.12).toFloat()))
                    }
                }
                stroke(arm)
            }
        }
        DoodleKind.GONDOLA -> {
            stroke(path { from(p(0.02, 0.16)); to(p(0.98, 0.04)) })
            stroke(path { from(p(0.5, 0.11)); to(p(0.5, 0.32)) })
            val tl = p(0.24, 0.32)
            val sz = Size(w * 0.52f, h * 0.5f)
            drawRoundRect(AppColors.cobalt, tl, sz, CornerRadius(w * 0.08f))
            drawRoundRect(ink, tl, sz, CornerRadius(w * 0.08f), style = line)
            for (x in listOf(0.3, 0.52)) drawRoundRect(ink, p(x, 0.4), Size(w * 0.17f, h * 0.18f), CornerRadius(2f), style = line)
        }
        DoodleKind.PEAK_FLAG -> {
            stroke(path { from(p(0.04, 0.92)); to(p(0.42, 0.3)); to(p(0.56, 0.5)); to(p(0.68, 0.38)); to(p(0.96, 0.92)) })
            val snow = path { from(p(0.32, 0.46)); to(p(0.42, 0.3)); to(p(0.5, 0.42)); to(p(0.44, 0.48)); to(p(0.38, 0.44)); close() }
            drawPath(snow, Color.White); stroke(snow)
            stroke(path { from(p(0.42, 0.3)); to(p(0.42, 0.04)) })
            val flag = path { from(p(0.42, 0.05)); to(p(0.66, 0.11)); to(p(0.42, 0.18)); close() }
            drawPath(flag, AppColors.cobalt); stroke(flag)
        }
        DoodleKind.SUN -> {
            val c = p(0.5, 0.5)
            drawCircle(AppColors.cobalt, w * 0.2f, c)
            drawCircle(ink, w * 0.2f, c, style = line)
            for (k in 0 until 8) {
                val a = k * PI / 4 + 0.2
                val r2 = if (k % 2 == 0) 0.46 else 0.4
                stroke(path {
                    from(Offset(c.x + (cos(a) * w * 0.3).toFloat(), c.y + (sin(a) * h * 0.3).toFloat()))
                    to(Offset(c.x + (cos(a) * w * r2).toFloat(), c.y + (sin(a) * h * r2).toFloat()))
                })
            }
        }
        DoodleKind.STAR -> {
            val star = path {
                for (k in 0..10) {
                    val a = k * PI / 5 - PI / 2
                    val r = if (k % 2 == 0) 0.44 else 0.2
                    val pt = p(0.5 + cos(a) * r, 0.52 + sin(a) * r)
                    if (k == 0) from(pt) else to(pt)
                }
                close()
            }
            drawPath(star, AppColors.cobalt); stroke(star)
            stroke(path { from(p(0.86, 0.08)); to(p(0.94, 0.0)); from(p(0.92, 0.2)); to(p(1.0, 0.18)) })
        }
        DoodleKind.SKIS -> {
            for ((ab, c) in listOf((p(0.14, 0.9) to p(0.8, 0.08)) to AppColors.cobalt, (p(0.86, 0.9) to p(0.2, 0.08)) to AppColors.violet)) {
                drawLine(ink, ab.first, ab.second, max(4.dp.toPx(), w * 0.13f), StrokeCap.Round)
                drawLine(c, ab.first, ab.second, max(2.dp.toPx(), w * 0.07f), StrokeCap.Round)
            }
        }
        DoodleKind.GOGGLES -> {
            stroke(path { from(p(0.0, 0.5)); quadraticTo(w * 0.5f, h * 0.36f, w * 1f, h * 0.5f) })
            val tl = p(0.12, 0.32)
            val sz = Size(w * 0.76f, h * 0.38f)
            drawRoundRect(Brush.linearGradient(listOf(AppColors.cobalt, AppColors.violet), p(0.2, 0.3), p(0.8, 0.7)), tl, sz, CornerRadius(h * 0.17f))
            drawRoundRect(ink, tl, sz, CornerRadius(h * 0.17f), style = line)
            drawLine(Color.White, p(0.24, 0.44), p(0.34, 0.4), line.width, StrokeCap.Round)
        }
        DoodleKind.SNOWMAN -> {
            val lowerC = p(0.5, 0.71)
            drawOval(Color.White, p(0.22, 0.46), Size(w * 0.56f, h * 0.5f))
            drawOval(ink, p(0.22, 0.46), Size(w * 0.56f, h * 0.5f), style = line)
            drawOval(Color.White, p(0.32, 0.14), Size(w * 0.36f, h * 0.36f))
            drawOval(ink, p(0.32, 0.14), Size(w * 0.36f, h * 0.36f), style = line)
            drawPath(path { from(p(0.52, 0.32)); to(p(0.68, 0.35)); to(p(0.52, 0.37)); close() }, AppColors.cobalt)
            for ((x, y) in listOf(0.44 to 0.27, 0.56 to 0.26, 0.5 to 0.62, 0.5 to 0.76)) drawCircle(ink, 1.6.dp.toPx(), p(x, y))
            stroke(path { from(p(0.3, 0.16)); to(p(0.7, 0.13)) })
            drawRoundRect(ink, p(0.38, 0.0), Size(w * 0.24f, h * 0.14f), CornerRadius(2f), style = line)
            lowerC.x
        }
        DoodleKind.SQUIGGLE -> {
            val sq = path {
                from(p(0.02, 0.6))
                for (k in 0 until 4) {
                    val x0 = 0.02 + k * 0.24
                    quadraticTo((w * (x0 + 0.04)).toFloat(), h * 0.2f, (w * (x0 + 0.12)).toFloat(), h * 0.4f)
                    quadraticTo((w * (x0 + 0.2)).toFloat(), h * 0.85f, (w * (x0 + 0.24)).toFloat(), h * 0.6f)
                }
            }
            drawPath(sq, AppColors.cobalt, style = Stroke(max(2.4.dp.toPx(), w * 0.04f), cap = StrokeCap.Round))
        }
    }
}

/** Handgezogener Marker-Strich (leicht schief, ungleich dick) als Pfad in [size]. */
fun markerStrokePath(size: Size): Path {
    val w = size.width
    val h = size.height
    return Path().apply {
        moveTo(0f, h / 2 + h * 0.15f)
        cubicTo(w * 0.35f, 0f, w * 0.7f, h, w, h / 2 - h * 0.1f)
        lineTo(w - 2f, h - h * 0.15f)
        cubicTo(w * 0.65f, h + h * 0.2f, w * 0.3f, h / 2, 3f, h)
        close()
    }
}

/** Leerer Zustand im Skizzenbuch-Stil: Doodle, kurze Überschrift, eine Zeile Erklärung, optional eine Aktion. */
@Composable
fun DoodleEmptyState(
    doodle: DoodleKind, title: String, message: String, blob: Color = AppColors.marker,
    action: (@Composable () -> Unit)? = null,
) {
    Column(
        Modifier.fillMaxWidth().padding(vertical = Spacing.xl),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Doodle(doodle, 88.dp, blob = blob)
        Text(title, style = AppText.title, color = AppColors.textPrimary, textAlign = TextAlign.Center)
        Text(message, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = AppColors.textSecondary, textAlign = TextAlign.Center)
        action?.invoke()
    }
}
