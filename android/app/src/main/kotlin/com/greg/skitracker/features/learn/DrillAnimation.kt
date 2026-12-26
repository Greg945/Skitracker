package com.greg.skitracker.features.learn

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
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
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.core.learn.RiderMotion
import com.greg.skitracker.core.learn.RiderPose
import com.greg.skitracker.core.learn.RiderState
import com.greg.skitracker.core.learn.Vec3
import com.greg.skitracker.core.learn.Viewpoint
import com.greg.skitracker.designsystem.AppColors
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.sin

/** Ab so vielen Grad je Sekunde erscheint der Pfeil an Zehen oder Fersen. */
private const val ARROW_FROM = 14

/** Ab dieser Neigung in Grad zeigt ein Pfeil, wo das Tal ist. */
private const val SLOPE_FROM = 3.0

/** Ab hier steht das Gewicht deutlich auf einem Fuß. */
internal const val LOADED = 0.35

internal val RiderState.Edge.color: Color
    get() = when (this) {
        RiderState.Edge.HEEL -> AppColors.violet
        RiderState.Edge.TOE -> AppColors.cobalt
        RiderState.Edge.FLAT -> AppColors.quiet
    }

/** Parallelprojektion der Hang-Koordinaten; oben auf dem Bildschirm ist immer wirklich oben. */
private class Camera(view: Viewpoint, slope: Double, private val mirrored: Boolean, private val target: Vec3, private val scale: Float, private val origin: Offset) {
    private val cs = cos(Math.toRadians(slope))
    private val ss = sin(Math.toRadians(slope))
    // Bei Goofy ist die Welt gespiegelt, also auch die Kamera, damit man denselben Hang sieht.
    private val ca = cos(Math.toRadians(view.azimuth))
    private val sa = sin(Math.toRadians(view.azimuth))
    private val ce = cos(Math.toRadians(view.elevation))
    private val se = sin(Math.toRadians(view.elevation))

    fun point(p: Vec3): Offset {
        val d = p - target
        val h = d.y * cs + d.z * ss
        val up = d.z * cs - d.y * ss
        val right = d.x * ca - h * sa
        val away = d.x * sa + h * ca
        val x = (right * scale).toFloat()
        return Offset(origin.x + if (mirrored) -x else x, origin.y - ((up * ce - away * se) * scale).toFloat())
    }

    /** Größer = näher an der Kamera. */
    fun depth(p: Vec3): Double {
        val h = p.y * cs + p.z * ss
        return (p.x * sa + h * ca) * ce + (p.z * cs - p.y * ss) * se
    }
}

/** Zeichnet die Übung zum Zeitpunkt [time]: Schnee, Spur, Board mit belasteter Kante, Fahrer. */
@Composable
internal fun DrillScene(motion: RiderMotion, time: () -> Float, view: Viewpoint, goofy: Boolean, modifier: Modifier = Modifier) {
    val path = remember { Path() }
    val trail = remember(motion) { Trail(motion) }
    val measurer = rememberTextMeasurer()
    val valley = remember(measurer) { measurer.measure("Tal", TextStyle(AppColors.textTertiary, 13.sp, FontWeight.Bold)) }
    // „Zehen hoch“, „Fersen tief“ …: Schlüssel ist (Zehen, hoch).
    val hints = remember(measurer) {
        listOf(true, false).flatMap { toes -> listOf(true, false).map { up -> toes to up } }.associateWith { (toes, up) ->
            measurer.measure((if (toes) "Zehen" else "Fersen") + if (up) " hoch" else " tief", TextStyle(AppColors.surface, 13.sp, FontWeight.Bold))
        }
    }
    Canvas(modifier) {
        val t = time().toDouble()
        val state = motion.state(t)
        val pose = RiderPose.of(state)
        val scale = min(size.width / motion.viewWidth.toFloat(), size.height / 2.35f)
        // Am Boden liegt der Körper neben dem Board: Das Bild rückt mit, damit Kopf und Hände Platz haben.
        val aside = (pose.hips - state.position).copy(z = 0.0) * maxOf(state.sit, state.kneel)
        val focus = state.position + aside + Vec3(0.0, 0.0, if (view == Viewpoint.TOP) 0.3 else 0.72)
        val camera = Camera(view, motion.slope, goofy, focus, scale, center)
        clipRect {
            snow(camera, state.position, valley.takeIf { motion.slope >= SLOPE_FROM }, path)
            track(camera, trail, t, path)
            gaze(camera, pose, state)
            rider(camera, pose, state, scale, path)
            edgeHint(camera, pose, state, motion.edgeChange(t), hints, path)
        }
    }
}

private fun DrawScope.snow(camera: Camera, around: Vec3, valley: TextLayoutResult?, path: Path) {
    drawRect(Brush.verticalGradient(listOf(AppColors.haze, AppColors.snow)))
    // Rillen quer zum Hang wie von der Pistenraupe: Sie machen die Bewegung und die Neigung sichtbar.
    val first = floor(around.y - 9).toInt()
    for (row in first..first + 18) {
        val y = row.toDouble()
        drawLine(AppColors.snowShade, camera.point(Vec3(around.x - 9, y, 0.0)), camera.point(Vec3(around.x + 9, y, 0.0)), 1.5.dp.toPx())
        // Kleine Schneebrocken an festen Stellen, damit man auch seitliche Bewegung sieht.
        for (k in -8..8) {
            val gx = floor(around.x) + k
            val hash = sin(gx * 12.9898 + y * 78.233) * 43758.5453
            val r = hash - floor(hash)
            if (r > 0.45) continue
            drawCircle(AppColors.snowShade, (1.5f + 3f * r.toFloat()).dp.toPx(), camera.point(Vec3(gx + r * 1.7, y + 0.5 - r, 0.0)))
        }
    }
    // Pfeil den Hang hinunter, nur wo es einen Hang gibt
    if (valley == null) return
    val direction = camera.point(Vec3(around.x, around.y + 1, 0.0)) - camera.point(around)
    val unit = direction / maxOf(direction.getDistance(), 1f)
    val shaft = unit * 34.dp.toPx()
    val from = Offset(16.dp.toPx() + maxOf(0f, -shaft.x), size.height - 20.dp.toPx() - shaft.y)
    val tip = from + shaft
    arrow(from, tip, AppColors.quiet, 2.5.dp.toPx(), path)
    drawText(valley, topLeft = Offset(maxOf(from.x, tip.x) + 14.dp.toPx(), (from.y + tip.y - valley.size.height) / 2))
}

/** Pfeil mit offener Spitze in Bildschirm-Koordinaten. */
private fun DrawScope.arrow(from: Offset, tip: Offset, color: Color, width: Float, path: Path, halo: Boolean = false) {
    val d = tip - from
    val unit = d / maxOf(d.getDistance(), 1f)
    val across = Offset(-unit.y, unit.x)
    val wing = width * 3
    path.reset()
    path.moveTo(from.x, from.y); path.lineTo(tip.x, tip.y)
    for (k in listOf(-1f, 1f)) {
        val end = tip - unit * wing + across * (wing * 0.8f * k)
        path.moveTo(end.x, end.y); path.lineTo(tip.x, tip.y)
    }
    if (halo) drawPath(path, AppColors.surface, style = Stroke(width * 2.2f, cap = StrokeCap.Round, join = StrokeJoin.Round))
    drawPath(path, color, style = Stroke(width, cap = StrokeCap.Round, join = StrokeJoin.Round))
}

/** Gestrichelte Linie von der Brille dorthin, wo der Fahrer hinschaut. */
private fun DrawScope.gaze(camera: Camera, p: RiderPose, s: RiderState) {
    if (s.recline > 0.3 || s.kneel > 0.3) return
    val from = p.head + p.look * 0.25
    drawLine(
        AppColors.accentText, camera.point(from), camera.point(from + p.look * 0.75), 2.dp.toPx(), StrokeCap.Round,
        PathEffect.dashPathEffect(floatArrayOf(1.dp.toPx(), 6.dp.toPx())),
    )
}

/** Schild und Pfeil an Zehen oder Fersen, solange sie sich heben oder senken. */
private fun DrawScope.edgeHint(
    camera: Camera, p: RiderPose, s: RiderState, change: Double, hints: Map<Pair<Boolean, Boolean>, TextLayoutResult>, path: Path,
) {
    if (s.engaged == RiderState.Edge.FLAT || s.sit > 0 || s.kneel > 0 || s.tuck > 0 || abs(change) < ARROW_FROM) return
    // Angehoben ist die freie Seite: auf der Fersenkante die Zehen, auf der Zehenkante die Fersen.
    val heel = s.engaged == RiderState.Edge.HEEL
    val free = p.center + p.toe * (if (heel) 0.46 else -0.46)
    val lifts = if (heel) change < 0 else change > 0
    val low = camera.point(free.copy(z = 0.02))
    val high = camera.point(free.copy(z = 0.38))
    val (from, tip) = if (lifts) low to high else high to low
    val label = hints.getValue(heel to lifts)
    val pad = 8.dp.toPx()
    val pill = Size(label.size.width + 2 * pad, label.size.height + pad)
    // Von oben gesehen wäre ein Pfeil nach oben nur ein Punkt: Dort sagt es das Schild allein, neben dem Board.
    val drawn = (high - low).getDistance() >= 14.dp.toPx()
    if (drawn) arrow(from, tip, AppColors.danger, 4.dp.toPx(), path, halo = true)
    // Vom Board weg, damit das Schild weder Nose noch Kante verdeckt.
    val out = low - camera.point(p.center)
    val unit = out / maxOf(out.getDistance(), 1f)
    val gap = (if (drawn) 14 else 6).dp.toPx()
    val middle = low + unit * (gap + abs(unit.x) * pill.width / 2 + abs(unit.y) * pill.height / 2)
    val at = Offset(
        (middle.x - pill.width / 2).coerceIn(pad, maxOf(pad, size.width - pill.width - pad)),
        (middle.y - pill.height / 2).coerceIn(pad, maxOf(pad, size.height - pill.height - pad)),
    )
    drawRoundRect(AppColors.danger, at, pill, CornerRadius(pill.height / 2))
    drawText(label, topLeft = at + Offset(pad, pad / 2))
}

/** Enden der belasteten Kante über die ganze Übung, einmal vorab gerechnet statt in jedem Bild. */
private class Trail(private val motion: RiderMotion) {
    private val points = List((motion.duration / STEP).toInt() + 1) { ends(it * STEP) }

    /** Die letzten sechs Sekunden bis [time]. */
    fun until(time: Double): List<Pair<Vec3, Vec3>> {
        val last = (time / STEP).toInt().coerceAtMost(points.size - 1)
        return points.subList(maxOf(0, last - (6 / STEP).toInt()), last + 1) + ends(time)
    }

    private fun ends(at: Double): Pair<Vec3, Vec3> {
        val s = motion.state(at)
        val p = RiderPose.of(s)
        // Beim Kantenwechsel wandert die Spur stufenlos über die Boardbreite.
        val side = (s.edge / 14).coerceIn(-1.0, 1.0) * RiderPose.BOARD_WIDTH / 2
        return p.onBoard(0.55, side).copy(z = 0.0) to p.onBoard(-0.55, side).copy(z = 0.0)
    }

    private companion object { const val STEP = 0.05 }
}

/** Fläche, die die belastete Kante im Schnee zurücklässt: schmal beim Fahren, breit beim Rutschen. */
private fun DrawScope.track(camera: Camera, trail: Trail, time: Double, path: Path) {
    val points = trail.until(time)
    fun project(ends: Pair<Vec3, Vec3>) = camera.point(ends.first) to camera.point(ends.second)
    var from = points.first()
    var last = project(from)
    for (to in points) {
        // Wer steht, zeichnet nichts.
        if ((to.first - from.first).length + (to.second - from.second).length < 0.002) continue
        val now = project(to)
        path.reset()
        path.moveTo(last.first.x, last.first.y); path.lineTo(now.first.x, now.first.y)
        path.lineTo(now.second.x, now.second.y); path.lineTo(last.second.x, last.second.y); path.close()
        drawPath(path, AppColors.snowShade)
        drawPath(path, AppColors.snowShade, style = Stroke(3.dp.toPx(), join = StrokeJoin.Round))
        last = now
        from = to
    }
}

private class Part(val depth: Double, val draw: () -> Unit)

private fun DrawScope.rider(camera: Camera, p: RiderPose, s: RiderState, scale: Float, path: Path) {
    val outline = 1.6.dp.toPx()
    fun meters(m: Double) = (m * scale).toFloat()
    fun limb(width: Double, color: Color, vararg points: Vec3) {
        val offsets = points.map(camera::point)
        for (k in 0..1) for ((a, b) in offsets.zipWithNext())
            drawLine(if (k == 0) AppColors.ink else color, a, b, meters(width) + if (k == 0) 2 * outline else 0f, StrokeCap.Round)
    }

    // Schatten von Board und Körper: Er zeigt, was den Schnee berührt.
    path.reset()
    val aside = Vec3(-p.along.y, p.along.x, 0.0)
    // Oval um [a], bis [b] in die Länge gezogen: ein einziger Umriss je Körperteil, sonst ruckelt es am Handy.
    fun shade(a: Vec3, b: Vec3, along: Double, across: Double) {
        val d = (b - a).copy(z = 0.0)
        for (i in 0 until 24) {
            val angle = i / 24.0 * 2 * PI
            val u = cos(angle)
            val v = sin(angle)
            // Welche Punkte zum fernen Ende gehören, entscheidet die Außenrichtung des Ovals.
            val far = (d dot p.along) * u / along + (d dot aside) * v / across > 0
            val o = camera.point(((if (far) b else a) + p.along * (u * along) + aside * (v * across)).copy(z = 0.0))
            if (i == 0) path.moveTo(o.x, o.y) else path.lineTo(o.x, o.y)
        }
        path.close()
    }
    shade(p.center, p.center, 0.85, 0.3)
    shade(p.hips, p.chest, 0.26, 0.20)
    shade(p.head, p.head, 0.17, 0.17)
    for (chain in listOf(
        listOf(p.frontHip, p.frontKnee, p.frontAnkle), listOf(p.backHip, p.backKnee, p.backAnkle),
        listOf(p.frontShoulder, p.frontElbow, p.frontHand), listOf(p.backShoulder, p.backElbow, p.backHand),
    )) for ((a, b) in chain.zipWithNext()) shade(a, b, 0.08, 0.08)
    if (s.freeFoot != null) shade(p.backAnkle, p.backAnkle, 0.16, 0.09)
    drawPath(path, AppColors.ink.copy(alpha = 0.12f))

    fun board() {
        val half = RiderPose.BOARD_WIDTH / 2
        val straight = RiderPose.BOARD_LENGTH / 2 - half
        fun outlineOf(from: Double, to: Double): Path = Path().apply {
            // Runde Enden mit leicht hochgezogener Nose und Tail
            val points = buildList {
                for (i in 0..36) {
                    val a = i / 36.0 * 2 * PI
                    val along = (if (cos(a) >= 0) straight else -straight) + cos(a) * half
                    if (along !in from..to) continue
                    val lift = maxOf(0.0, abs(along) - 0.58) * 0.3
                    add(p.onBoard(along, sin(a) * half) + p.boardUp * lift)
                }
            }
            points.forEachIndexed { i, v -> camera.point(v).let { if (i == 0) moveTo(it.x, it.y) else lineTo(it.x, it.y) } }
            close()
        }
        val whole = outlineOf(-1.0, 1.0)
        drawPath(whole, AppColors.ink, style = Stroke(meters(0.03) + 2 * outline, join = StrokeJoin.Round))
        drawPath(whole, AppColors.surface)
        drawPath(outlineOf(straight - 0.05, 1.0), AppColors.marker)
        if (s.engaged != RiderState.Edge.FLAT) {
            val side = if (s.engaged == RiderState.Edge.TOE) half else -half
            drawLine(s.engaged.color, camera.point(p.onBoard(straight, side)), camera.point(p.onBoard(-straight, side)), 4.5.dp.toPx(), StrokeCap.Round)
        }
    }

    fun leg(ankle: Vec3, knee: Vec3, hip: Vec3, color: Color) {
        val front = ankle === p.frontAnkle
        // Der freie Fuß zeigt beim Abstoßen nach vorne und steht auf dem Board quer.
        val push = if (front) 0.0 else ((s.freeFoot?.y ?: 0.0) / 0.40).coerceIn(0.0, 1.0)
        val foot = p.toe.mix(p.along, push).normalized()
        // Der Schuh, auf dem das Gewicht steht, leuchtet.
        val loaded = if (front) s.weight > LOADED else s.weight < -LOADED
        val sole = ankle - p.boardUp * 0.03
        limb(0.11, if (loaded) AppColors.marker else AppColors.ink, sole - foot * 0.07, sole + foot * 0.14)
        limb(0.13, color, ankle + (knee - ankle) * 0.25, knee, hip)
        limb(0.12, if (loaded) AppColors.marker else AppColors.ink, ankle, ankle + (knee - ankle) * 0.35)
    }

    val parts = listOf(
        Part(-1e6) { board() },
        Part(camera.depth(p.frontKnee)) { leg(p.frontAnkle, p.frontKnee, p.frontHip, AppColors.rockLight) },
        Part(camera.depth(p.backKnee)) { leg(p.backAnkle, p.backKnee, p.backHip, AppColors.rockDark) },
        Part(camera.depth(p.hips.mix(p.chest, 0.5))) { limb(0.29, AppColors.violet, p.hips + (p.chest - p.hips) * 0.15, p.chest) },
        Part(camera.depth(p.frontElbow)) { arm(::limb, p.frontShoulder, p.frontElbow, p.frontHand) },
        Part(camera.depth(p.backElbow)) { arm(::limb, p.backShoulder, p.backElbow, p.backHand) },
        Part(camera.depth(p.head)) { head(camera, p, meters(0.135), meters(0.075), outline) },
    )
    parts.sortedBy { it.depth }.forEach { it.draw() }
}

private fun arm(limb: (Double, Color, Array<out Vec3>) -> Unit, shoulder: Vec3, elbow: Vec3, hand: Vec3) {
    limb(0.10, AppColors.violet, arrayOf(shoulder, elbow, hand))
    limb(0.09, AppColors.ink, arrayOf(hand, hand + (hand - elbow) * 0.15))
}

/** Helm mit Brille auf der Seite, zu der der Fahrer schaut. */
private fun DrawScope.head(camera: Camera, p: RiderPose, radius: Float, goggles: Float, outline: Float) {
    val c = camera.point(p.head)
    val visor = p.head + p.look * 0.115
    val behind = camera.depth(visor) < camera.depth(p.head) - 0.02
    fun visor() {
        val side = Vec3(-p.look.y, p.look.x, 0.0) * 0.075
        val a = camera.point(visor - side)
        val b = camera.point(visor + side)
        drawLine(AppColors.ink, a, b, goggles + 2 * outline, StrokeCap.Round)
        drawLine(AppColors.cobaltSoft, a, b, goggles, StrokeCap.Round)
    }
    if (behind) visor()
    drawCircle(AppColors.ink, radius + outline, c)
    drawCircle(AppColors.marker, radius, c)
    if (!behind) visor()
}

/**
 * Nahaufnahme von der Schmalseite des Boards: wie stark es gekippt ist und welche Kante im Schnee steckt. Die Zehen
 * zeigen immer nach rechts; der Hang fällt zu der Seite ab, auf der gerade das Tal liegt.
 */
@Composable
internal fun EdgeDiagram(motion: RiderMotion, time: () -> Float, modifier: Modifier = Modifier) {
    val path = remember { Path() }
    val measurer = rememberTextMeasurer()
    val (heelLabel, toeLabel) = remember(measurer) {
        listOf("Ferse", "Zehen").map { measurer.measure(it, TextStyle(AppColors.textSecondary, 11.sp, FontWeight.SemiBold)) }
    }
    Canvas(modifier) {
        val t = time().toDouble()
        val s = motion.state(t)
        val board = size.height * 0.85f
        val base = Offset(center.x, size.height * 0.72f)
        val slope = (motion.slope * sin(Math.toRadians(s.yaw))).toFloat()
        // Etwas übertrieben, sonst sieht man kleine Winkel nicht.
        val tilt = (s.edge * 1.2).coerceIn(-60.0, 60.0).toFloat()
        clipRect {
            rotate(slope, base) {
                drawRect(AppColors.snowShade, Offset(-size.width, base.y), Size(size.width * 3, size.height * 2))
                val contact = Offset(base.x + (if (tilt > 0) board / 2 else -board / 2), base.y)
                rotate(tilt, if (s.engaged == RiderState.Edge.FLAT) base else contact) {
                    val thick = 5.dp.toPx()
                    val y = base.y - thick / 2
                    // Boot: Sohle und nach vorne geneigter Schaft
                    drawLine(AppColors.ink, Offset(base.x - board * 0.27f, y - thick * 1.7f), Offset(base.x + board * 0.3f, y - thick * 1.7f), thick * 1.9f, StrokeCap.Round)
                    drawLine(AppColors.ink, Offset(base.x - board * 0.2f, y - thick * 2), Offset(base.x - board * 0.08f, y - board * 0.55f), thick * 2.9f, StrokeCap.Round)
                    drawLine(AppColors.ink, Offset(base.x - board / 2, y), Offset(base.x + board / 2, y), thick, StrokeCap.Round)
                    if (s.engaged != RiderState.Edge.FLAT) drawCircle(s.engaged.color, thick * 1.1f, Offset(contact.x, y))
                }
                val change = motion.edgeChange(t)
                if (s.engaged != RiderState.Edge.FLAT && s.support == RiderState.Support.FEET && abs(change) >= ARROW_FROM) {
                    val heel = s.engaged == RiderState.Edge.HEEL
                    val x = base.x + (if (heel) 1 else -1) * board * 0.72f
                    val low = Offset(x, base.y - 8.dp.toPx())
                    val high = Offset(x, base.y - 32.dp.toPx())
                    if (if (heel) change < 0 else change > 0) arrow(low, high, AppColors.danger, 3.dp.toPx(), path)
                    else arrow(high, low, AppColors.danger, 3.dp.toPx(), path)
                }
            }
            drawText(heelLabel, topLeft = Offset(0f, size.height - heelLabel.size.height))
            drawText(toeLabel, topLeft = Offset(size.width - toeLabel.size.width, size.height - toeLabel.size.height))
        }
    }
}

/** Board von oben: farbige Kante, wo Druck ist, und ein Punkt für das Gewicht. */
@Composable
internal fun PressureDiagram(state: () -> RiderState, goofy: Boolean, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    val (front, back) = remember(measurer) {
        listOf("vorne", "hinten").map { measurer.measure(it, TextStyle(AppColors.textSecondary, 11.sp, FontWeight.SemiBold)) }
    }
    Canvas(modifier) {
        val s = state()
        val mirror = if (goofy) -1f else 1f
        val w = size.width * 0.9f
        val h = min(size.height * 0.62f, w * 0.24f)
        val left = center.x - w / 2
        val top = (size.height - front.size.height - h) / 2
        val middle = top + h / 2
        val radius = CornerRadius(h / 2)
        val line = 1.5.dp.toPx()
        drawRoundRect(AppColors.surface, Offset(left, top), Size(w, h), radius)
        // Nose links bei Regular (linker Fuß vorne), Zehen oben: so sieht man das Board, wenn man darauf steht.
        val nose = Path().apply {
            val x = center.x - mirror * w / 2
            addRoundRect(androidx.compose.ui.geometry.RoundRect(left, top, left + w, top + h, radius))
            val cut = Path().apply { addRect(androidx.compose.ui.geometry.Rect(min(x, x + mirror * h / 2), top, maxOf(x, x + mirror * h / 2), top + h)) }
            op(this, cut, androidx.compose.ui.graphics.PathOperation.Intersect)
        }
        drawPath(nose, AppColors.marker)
        drawRoundRect(AppColors.ink, Offset(left, top), Size(w, h), radius, style = Stroke(line))
        if (s.engaged != RiderState.Edge.FLAT) {
            val y = if (s.engaged == RiderState.Edge.TOE) top else top + h
            drawLine(s.engaged.color, Offset(left + h / 2, y), Offset(left + w - h / 2, y), 5.dp.toPx(), StrokeCap.Round)
        }
        val stance = w * 0.2f
        for (k in listOf(-1f, 1f)) drawRoundRect(
            AppColors.pause, Offset(center.x + k * stance - h * 0.15f, top + h * 0.14f), Size(h * 0.3f, h * 0.72f), CornerRadius(h * 0.15f),
        )
        val (atLeft, atRight) = if (goofy) back to front else front to back
        drawText(atLeft, topLeft = Offset(left, size.height - atLeft.size.height))
        drawText(atRight, topLeft = Offset(left + w - atRight.size.width, size.height - atRight.size.height))
        // Wer sitzt, liegt oder kniet, steht nicht auf dem Board.
        if (s.support != RiderState.Support.FEET) return@Canvas
        val y = middle - (s.edge / 28).coerceIn(-1.0, 1.0).toFloat() * h * 0.36f
        val dot = Offset(center.x - mirror * s.weight.toFloat() * stance, y)
        drawCircle(AppColors.ink, h * 0.22f + line, dot)
        drawCircle(AppColors.danger, h * 0.22f, dot)
    }
}
