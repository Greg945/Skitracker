package com.greg.skitracker.features.share

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import com.greg.skitracker.core.analysis.SpeedHeatmap
import com.greg.skitracker.core.analysis.SpeedScale
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import kotlin.math.max
import kotlin.math.min

/**
 * Das Teilen-Bild (wie `ShareCard` auf iOS): Datum, Skigebiet, Track nach Tempo eingefärbt und die wichtigsten
 * Zahlen. 360 × 450 Punkte mal 3 = 1080 × 1350 Pixel, passt für Instagram und Nachrichten.
 */
object ShareCard {
    private const val W = 360f
    private const val H = 450f
    private const val SCALE = 3f
    private const val PAD = 20f

    fun render(day: DayRecord, points: List<TrackPoint>, segments: List<Segment>, resortName: String?): Bitmap {
        val bitmap = Bitmap.createBitmap((W * SCALE).toInt(), (H * SCALE).toInt(), Bitmap.Config.ARGB_8888)
        val c = Canvas(bitmap)
        c.scale(SCALE, SCALE)
        // Seit iOS 4.14 auf Kobalt: Datum und Skigebiet oben, Track auf weißer Tafel, Zahlen in Weiß.
        c.drawColor(AppColors.cobalt.toArgb())
        val summary = DaySummary(segments)
        val pad = 24f
        val white = Color.White
        val soft = Color.White.copy(alpha = 0.85f)
        val weekday = java.time.format.DateTimeFormatter.ofPattern("EEEE, d. MMMM", java.util.Locale.forLanguageTag("de-AT"))
            .format(java.time.Instant.ofEpochMilli((day.startDate * 1000).toLong()).atZone(java.time.ZoneId.systemDefault()))
        text(c, fit(weekday, 24f, W - 2 * pad), pad, 46f, 24f, white, Typeface.BOLD)
        text(c, fit(resortName ?: "Skitag", 14f, W - 2 * pad), pad, 66f, 14f, soft, Typeface.NORMAL)

        val box = RectF(pad, 82f, W - pad, 300f)
        c.drawRoundRect(box, 14f, 14f, fill(Color.White))
        c.drawRoundRect(box, 14f, 14f, stroke(AppColors.outline, 2f))
        sketch(c, box, points, segments)

        text(c, fit(Format.altitude(day.descent), 42f, W / 2 + 40f), pad, 350f, 42f, white, Typeface.BOLD)
        text(c, "bergab", pad, 366f, 13f, soft, Typeface.NORMAL)
        // Höchsttempo als Marker-Kapsel rechts.
        val speed = Format.speed(day.maxSpeed)
        val sp = paint(17f, AppColors.ink, Typeface.BOLD)
        val sw = sp.measureText(speed) + 24f
        val cap = RectF(W - pad - sw, 324f, W - pad, 354f)
        c.drawRoundRect(cap, 15f, 15f, fill(AppColors.marker))
        c.drawRoundRect(cap, 15f, 15f, stroke(AppColors.outline, 2f))
        c.drawText(speed, cap.left + 12f, cap.bottom - 9f, sp)

        val values = listOfNotNull("${summary.runs.size}" to "Abfahrten", "${summary.lifts.size}" to "Lifte", Format.distance(day.distance) to "Strecke",
            summary.longestRun?.let { Format.distance(it.distance) to "längste" })
        val col = (W - 2 * pad) / values.size
        values.forEachIndexed { i, (v, l) ->
            text(c, fit(v, 17f, col - 4f), pad + i * col, 400f, 17f, white, Typeface.BOLD)
            text(c, l, pad + i * col, 414f, 11f, soft, Typeface.NORMAL)
        }
        text(c, "Skitracker", pad, 436f, 11f, Color.White.copy(alpha = 0.7f), Typeface.BOLD)
        return bitmap
    }

    /** Berge vor Himmel, wie `AlpineScene`. */
    private fun scene(c: Canvas) {
        val h = 160f
        val sky = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, 0f, h, AppColors.skyHigh.toArgb(), AppColors.haze.toArgb(), Shader.TileMode.CLAMP)
        }
        c.drawRect(0f, 0f, W, h, sky)
        fun ridge(color: Color, vararg xy: Float) {
            val p = Path().apply {
                moveTo(0f, h)
                for (i in xy.indices step 2) lineTo(xy[i], xy[i + 1])
                lineTo(W, h); close()
            }
            c.drawPath(p, fill(color))
        }
        ridge(AppColors.rockLight.copy(alpha = 0.7f), 0f, 120f, 70f, 92f, 120f, 108f, 190f, 74f, 250f, 104f, 310f, 82f, 360f, 110f)
        ridge(AppColors.rock.copy(alpha = 0.55f), 0f, 140f, 60f, 118f, 140f, 132f, 220f, 100f, 290f, 128f, 360f, 120f)
        // Schneefläche als Übergang zur Seite.
        val snow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, h - 30f, 0f, h, AppColors.snowShade.toArgb(), AppColors.page.toArgb(), Shader.TileMode.CLAMP)
        }
        c.drawRect(0f, h - 30f, W, h, snow)
    }

    /** Der Track als Linie ohne Karte: Abfahrten nach Tempo, Lifte gestrichelt (wie `TrackSketch`). */
    private fun sketch(c: Canvas, box: RectF, points: List<TrackPoint>, segments: List<Segment>) {
        if (points.size < 2) return
        val proj = LocalProjection(points[points.size / 2].coordinate)
        val xy = points.map { proj.project(it.coordinate) }
        val minE = xy.minOf { it.east }; val maxE = xy.maxOf { it.east }
        val minN = xy.minOf { it.north }; val maxN = xy.maxOf { it.north }
        val pad = 16f
        val scale = min((box.width() - 2 * pad) / max(maxE - minE, 50.0), (box.height() - 2 * pad) / max(maxN - minN, 50.0)).toFloat()
        val ox = box.left + (box.width() - (maxE - minE).toFloat() * scale) / 2
        val oy = box.top + (box.height() - (maxN - minN).toFloat() * scale) / 2
        fun x(i: Int) = ox + (xy[i].east - minE).toFloat() * scale
        fun y(i: Int) = box.bottom - (oy - box.top) - (xy[i].north - minN).toFloat() * scale
        fun path(range: IntRange) = Path().apply {
            moveTo(x(range.first), y(range.first))
            for (i in range.first + 1..range.last) lineTo(x(i), y(i))
        }
        val segs = segments.ifEmpty { listOf(Segment(SegmentKind.OTHER, points.first().timestamp, points.last().timestamp, 0, points.size - 1)) }
        for (s in segs.filter { it.kind != SegmentKind.RUN }) {
            val hi = min(s.endIndex + 1, points.size - 1)
            if (hi <= s.startIndex) continue
            val p = stroke(if (s.kind == SegmentKind.LIFT) AppColors.lift else AppColors.textTertiary.copy(alpha = 0.6f), 1.5f)
            if (s.kind == SegmentKind.LIFT) p.pathEffect = DashPathEffect(floatArrayOf(3f, 3f), 0f)
            c.drawPath(path(s.startIndex..hi), p)
        }
        for (s in segs.filter { it.kind == SegmentKind.RUN }) {
            val hi = min(s.endIndex + 1, points.size - 1)
            for (piece in SpeedHeatmap.pieces(points, s.startIndex..hi)) {
                val p = stroke(Color(SpeedScale.argb(piece.speed)), 3f)
                c.drawPath(path(piece.range), p)
            }
        }
    }

    private fun big(c: Canvas, value: String, label: String, x: Float, y: Float) {
        text(c, fit(value, 30f, W / 2 - PAD), x, y, 30f, AppColors.textPrimary, Typeface.NORMAL, light = true)
        text(c, label, x, y + 16f, 12f, AppColors.textSecondary, Typeface.NORMAL)
    }

    private fun small(c: Canvas, value: String, label: String, x: Float, y: Float) {
        text(c, value, x, y, 17f, AppColors.textPrimary, Typeface.BOLD)
        text(c, label, x, y + 14f, 11f, AppColors.textSecondary, Typeface.NORMAL)
    }

    private fun fit(s: String, size: Float, width: Float): String = s.takeIf { paint(size, AppColors.textPrimary, Typeface.NORMAL).measureText(it) <= width }
        ?: (s.dropLast(1).let { var t = it; while (t.isNotEmpty() && paint(size, AppColors.textPrimary, Typeface.NORMAL).measureText("$t…") > width) t = t.dropLast(1); "$t…" })

    private fun text(c: Canvas, s: String, x: Float, y: Float, size: Float, color: Color, style: Int, light: Boolean = false) {
        val p = paint(size, color, style)
        if (light) p.typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
        c.drawText(s, x, y, p)
    }

    private fun paint(size: Float, color: Color, style: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size; this.color = color.toArgb(); typeface = Typeface.create(Typeface.SANS_SERIF, style)
    }

    private fun fill(color: Color) = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color.toArgb(); style = Paint.Style.FILL }

    private fun stroke(color: Color, width: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color.toArgb(); style = Paint.Style.STROKE; strokeWidth = width
        strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
    }
}
