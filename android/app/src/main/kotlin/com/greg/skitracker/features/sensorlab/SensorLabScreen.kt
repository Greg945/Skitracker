package com.greg.skitracker.features.sensorlab

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material.icons.filled.Compress
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.GpsFixed
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.OpenWith
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.South
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.sensors.ChannelStats
import com.greg.skitracker.core.sensors.ChartPoint
import com.greg.skitracker.core.sensors.Inclinometer
import com.greg.skitracker.core.sensors.LabChannel
import com.greg.skitracker.core.sensors.LabSensor
import com.greg.skitracker.core.sensors.SensorSeries
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PisteDot
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.Stat
import com.greg.skitracker.designsystem.StatGrid
import com.greg.skitracker.infrastructure.LabSensorReader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.tan

/** Messkanäle (x, y, z, Betrag, …), gut unterscheidbar auf Hell. */
private val channelColors = listOf(0xFFD9363E, 0xFF3F8A00, 0xFF2A6FDB, 0xFFE35D00, 0xFF8A55D9, 0xFF1C93A0).map { Color(it) }
private fun channelColor(index: Int) = channelColors[index % channelColors.size]

/**
 * Sensor-Labor (Einstellungen → Entwickler, wie `SensorLabView.swift`): jeder Sensor des Handys einzeln mit Live-Kurven und
 * CSV-Export, dazu kleine Experimente und eine Übersicht, welche Sensoren die Aufzeichnung wofür nutzt.
 */
@Composable
fun SensorLabScreen() {
    val context = LocalContext.current
    val nav = navigator
    fun note(sensor: LabSensor, available: String) = if (LabSensorReader.isAvailable(context, sensor)) available else "Auf diesem Gerät nicht verfügbar"
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Sensor-Labor", onBack = { nav.pop() })
        PageScroll(spacing = Spacing.m) {
            SectionTitle("Experimente")
            AppCard(padding = Spacing.m) {
                LabRow("Hangneigung", note(LabSensor.GRAVITY, "Handy auf den Hang legen: Winkel, Gefälle, Pistenfarbe"), Icons.Filled.Landscape,
                    !LabSensorReader.isAvailable(context, LabSensor.GRAVITY)) { nav.push(Screen.Inclinometer) }
                HorizontalDivider(color = AppColors.stroke)
                LabRow("Höhen-Vergleich", note(LabSensor.ALTITUDE_COMPARISON, "GPS und Barometer gleichzeitig"), LabSensor.ALTITUDE_COMPARISON.icon,
                    !LabSensorReader.isAvailable(context, LabSensor.ALTITUDE_COMPARISON)) { nav.push(Screen.SensorLabDetail(LabSensor.ALTITUDE_COMPARISON)) }
            }
            for (group in LabSensor.Group.entries) {
                SectionTitle(group.title)
                AppCard(padding = Spacing.m) {
                    LabSensor.entries.filter { it.group == group && it != LabSensor.ALTITUDE_COMPARISON }.forEachIndexed { i, sensor ->
                        if (i > 0) HorizontalDivider(color = AppColors.stroke)
                        LabRow(sensor.title, note(sensor, sensor.channels.filter { it.charted }.joinToString(" · ") { it.name }), sensor.icon,
                            !LabSensorReader.isAvailable(context, sensor)) { nav.push(Screen.SensorLabDetail(sensor)) }
                    }
                }
            }
            SectionTitle("Was die Aufzeichnung nutzt")
            AppCard(padding = Spacing.m) {
                Strategy("GPS", "Position, Tempo (Doppler) und Strecke, dazu die Höhe, wenn das Handy kein Barometer hat.", Icons.Filled.GpsFixed, AppColors.success)
                Strategy("Barometer", "Höhenmeter und Lift-Erkennung: auf Dezimeter fein, aber driftet mit dem Wetter. Viele Android-Handys haben keins.", Icons.Filled.Compress, AppColors.success)
                Strategy("Beschleunigung + Gyroskop", "Nur mit Technik-Analyse oder den Profilen „Technik“ und „Maximal“: Kurvenlage, Sprünge, Stöße für den Sturz-Hinweis. Sonst aus (Akku).",
                    Icons.Filled.ScreenRotation, AppColors.warning)
                Strategy("Magnetfeld / Kompass", "Nicht genutzt: bringt für Strecke und Tempo nichts und wird von Liftstützen gestört.", Icons.Filled.Explore, AppColors.textTertiary)
            }
            Footnote("Messungen hier laufen nur, solange die Ansicht offen ist. CSV-Export nach „Pause“ über das Teilen-Symbol oben rechts.")
        }
    }
}

@Composable
private fun LabRow(title: String, subtitle: String, icon: ImageVector, dimmed: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).heightIn(min = 52.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Icon(icon, null, tint = if (dimmed) AppColors.quiet else AppColors.accent, modifier = Modifier.size(24.dp))
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (dimmed) AppColors.textTertiary else AppColors.textPrimary)
            Text(subtitle, fontSize = 12.sp, color = AppColors.textSecondary)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = AppColors.textTertiary)
    }
}

@Composable
private fun Strategy(title: String, role: String, icon: ImageVector, tint: Color) {
    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Icon(icon, null, tint = tint, modifier = Modifier.size(22.dp))
        Column {
            Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            Text(role, fontSize = 12.sp, color = AppColors.textSecondary)
        }
    }
}

@Composable
private fun Footnote(text: String) = Text(text, fontSize = 12.sp, color = AppColors.textSecondary)

// Ein Sensor

/** Was die Ansicht zeigt: ausgedünnte Kurven und Kennzahlen, höchstens zehnmal je Sekunde neu. */
private data class Frame(
    val curves: List<List<ChartPoint>> = emptyList(),
    val latest: List<Double> = emptyList(),
    val stats: List<ChannelStats> = emptyList(),
    val count: Int = 0,
    val duration: Double = 0.0,
    val rate: Double? = null,
    /** Zeitachse der Kurven in s seit Messbeginn. */
    val from: Double = 0.0,
    val to: Double = 10.0,
    val error: String? = null,
)

/** Eine Messung: Sensor lesen und alles sammeln (Hauptthread). Bei 100 Hz würde Compose sonst bei jedem Wert neu zeichnen. */
private class LabMeasurement(context: Context, val sensor: LabSensor) {
    private var origin: Double? = null
    var series = SensorSeries(sensor.channels.size)
        private set
    /** Beginn in Sekunden seit 1970. */
    var startDate = System.currentTimeMillis() / 1000.0
        private set
    private val reader = LabSensorReader(context) { time, values ->
        val t = time - (origin ?: time.also { origin = it; startDate = System.currentTimeMillis() / 1000.0 })
        // Zeitsprünge rückwärts (z. B. alter GPS-Punkt) nicht einsortieren.
        if (t >= (series.lastTime ?: 0.0)) series.append(t, values)
    }

    fun start(rate: Int) = reader.start(sensor, rate)
    fun stop() = reader.stop()
    fun reset() { series = SensorSeries(sensor.channels.size); origin = null }

    fun frame(window: Int): Frame {
        val end = maxOf(series.lastTime ?: 0.0, window.toDouble())
        return Frame(
            sensor.channels.mapIndexed { i, c -> if (c.charted) series.window(i, window.toDouble()) else emptyList() },
            series.latest, series.stats, series.count + series.dropped, series.duration, series.rate, end - window, end, reader.error,
        )
    }
}

/** Ein Sensor im Labor: aktuelle Werte, Live-Kurven je Kanal, Statistik, Start/Pause, Leeren und Export als CSV. */
@Composable
fun SensorLabDetailScreen(sensor: LabSensor) {
    val context = LocalContext.current
    val nav = navigator
    val scope = rememberCoroutineScope()
    val measurement = remember(sensor) { LabMeasurement(context, sensor) }
    var running by remember { mutableStateOf(true) }
    var rate by remember { mutableStateOf(50) }
    var window by remember { mutableStateOf(10) }
    var frame by remember { mutableStateOf(Frame()) }
    val visible = rememberIsVisible()
    DisposableEffect(running && visible, rate) {
        if (running && visible) measurement.start(rate)
        onDispose { measurement.stop() }
    }
    LaunchedEffect(running, window) {
        do { frame = measurement.frame(window); delay(100) } while (running)
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(sensor.title, onBack = { nav.pop() }) {
            if (!running && frame.count > 0) IconButton({
                scope.launch { share(context, measurement) }
            }) { Icon(Icons.Filled.Share, "CSV teilen", tint = AppColors.textPrimary) }
        }
        PageScroll(spacing = Spacing.m) {
            AppCard {
                Text(sensor.summary, fontSize = 15.sp, color = AppColors.textPrimary)
                Footnote(sensor.usage)
            }
            frame.error?.let { Banner(it, AppColors.danger) }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                PrimaryButton(if (running) "Pause" else "Start", Modifier.weight(1f), if (running) Icons.Filled.Pause else Icons.Filled.PlayArrow) { running = !running }
                SecondaryButton("Leeren", Modifier.weight(1f), Icons.Filled.Delete, AppColors.danger) { measurement.reset(); frame = measurement.frame(window) }
            }
            if (sensor.supportsRate) GroupPicker(rate, LabSensor.rates.map { it to "$it Hz" }, { rate = it })
            GroupPicker(window, listOf(5, 10, 30, 60).map { it to "$it s" }, { window = it })
            if (sensor.combinedChart) CombinedCard(sensor.channels, frame)
            else sensor.channels.forEachIndexed { i, channel -> if (channel.charted) ChannelCard(channel, i, frame) }
            val plain = sensor.channels.withIndex().filter { !it.value.charted }
            if (plain.isNotEmpty()) AppCard(padding = Spacing.m) { StatGrid(plain.map { (i, c) -> c.name to value(frame.latest.getOrNull(i), c) }, columns = 2) }
            AppCard(padding = Spacing.m) {
                StatGrid(listOf("Messungen" to "${frame.count}", "Dauer" to Format.duration(frame.duration), "Rate" to (frame.rate?.let { Format.decimal(it, 1) + " Hz" } ?: "–")))
            }
        }
    }
}

/** Im Hintergrund nichts messen: Android liefert dort ohnehin kaum Werte, und es kostet nur Akku. */
@Composable
private fun rememberIsVisible(): Boolean {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var visible by remember { mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) }
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, _ -> visible = lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    return visible
}

private suspend fun share(context: Context, measurement: LabMeasurement) {
    val uri = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "share").apply { mkdirs() }
        val stamp = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd_HH-mm-ss"))
        val file = File(dir, "Skitracker_${measurement.sensor.id}_$stamp.csv")
        file.writeText(measurement.series.csv(measurement.sensor.channels, measurement.startDate))
        FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    }
    val send = Intent(Intent.ACTION_SEND).setType("text/csv").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(send, "CSV teilen").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** Karte eines Kanals: aktueller Wert, Kurve, Min/Ø/Max. */
@Composable
private fun ChannelCard(channel: LabChannel, index: Int, frame: Frame) {
    val stats = frame.stats.getOrNull(index) ?: ChannelStats()
    AppCard(padding = Spacing.m) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            PisteDot(channelColor(index))
            Text(channel.name, Modifier.weight(1f), style = AppText.eyebrow, color = AppColors.textSecondary)
            Text(value(frame.latest.getOrNull(index), channel), style = AppText.metricSmall, color = AppColors.textPrimary)
        }
        LabChart(listOf(channelColor(index) to frame.curves.getOrElse(index) { emptyList() }), frame, 110)
        StatGrid(listOf("Min" to value(stats.range?.first, channel), "Ø" to value(stats.mean, channel), "Max" to value(stats.range?.second, channel)))
    }
}

/** Alle Kanäle in einem Diagramm (Höhen-Vergleich). */
@Composable
private fun CombinedCard(channels: List<LabChannel>, frame: Frame) {
    AppCard(padding = Spacing.m) {
        Row {
            channels.forEachIndexed { i, c ->
                Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    PisteDot(channelColor(i))
                    Stat(c.name, value(frame.latest.getOrNull(i), c))
                }
            }
        }
        LabChart(channels.indices.map { channelColor(it) to frame.curves.getOrElse(it) { emptyList() } }, frame, 220)
        Footnote("Spanne je Quelle: " + channels.withIndex().joinToString(" · ") { (i, c) ->
            c.name + " " + (frame.stats.getOrNull(i)?.range?.let { (lo, hi) -> Format.decimal(hi - lo, 1) + " m" } ?: "–")
        })
    }
}

private fun value(v: Double?, channel: LabChannel): String =
    if (v == null || !v.isFinite()) "–" else Format.decimal(v, channel.digits) + " " + channel.unit

/** Liniendiagramm mit Achsen, ohne Animation (wird zehnmal je Sekunde neu gezeichnet). */
@Composable
private fun LabChart(series: List<Pair<Color, List<ChartPoint>>>, frame: Frame, height: Int) {
    val measurer = rememberTextMeasurer()
    val style = TextStyle(fontSize = 10.sp, color = AppColors.textTertiary)
    Canvas(Modifier.fillMaxWidth().height(height.dp)) {
        val all = series.flatMap { it.second }
        val low = all.minOfOrNull { it.v } ?: 0.0
        val high = all.maxOfOrNull { it.v } ?: 1.0
        // Ruhige Sensoren nicht auf ihr Rauschen vergrößern: mindestens ein kleiner Bereich.
        val pad = maxOf((high - low) * 0.08, 0.05)
        val bottom = low - pad
        val span = high - low + 2 * pad
        val left = 44.dp.toPx()
        val chart = size.height - 16.dp.toPx()
        fun y(v: Double) = (chart * (1 - (v - bottom) / span)).toFloat()
        fun x(t: Double) = left + ((size.width - left) * (t - frame.from) / (frame.to - frame.from)).toFloat()
        val step = niceStep(span / 3)
        val digits = maxOf(0, -floor(log10(step)).toInt())
        var tick = kotlin.math.ceil(bottom / step) * step
        while (tick <= bottom + span) {
            drawLine(AppColors.stroke, Offset(left, y(tick)), Offset(size.width, y(tick)))
            val label = measurer.measure(Format.decimal(if (tick == 0.0) 0.0 else tick, digits), style)
            drawText(label, topLeft = Offset(0f, (y(tick) - label.size.height / 2f).coerceIn(0f, maxOf(0f, chart - label.size.height))))
            tick += step
        }
        for (i in 0..3) {
            val t = frame.from + (frame.to - frame.from) * i / 3
            val label = measurer.measure("${t.roundToInt()} s", style)
            drawText(label, topLeft = Offset((x(t) - label.size.width / 2f).coerceIn(left, size.width - label.size.width), size.height - label.size.height))
        }
        clipRect(left, 0f, size.width, chart) {
            for ((color, points) in series) {
                if (points.size < 2) continue
                val path = Path()
                points.forEachIndexed { i, p -> if (i == 0) path.moveTo(x(p.t), y(p.v)) else path.lineTo(x(p.t), y(p.v)) }
                drawPath(path, color, style = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
        }
    }
}

/** Runder Abstand der Hilfslinien: 1, 2 oder 5 mal eine Zehnerpotenz. */
private fun niceStep(raw: Double): Double {
    val base = 10.0.pow(floor(log10(raw)))
    return base * when { raw / base <= 1 -> 1; raw / base <= 2 -> 2; raw / base <= 5 -> 5; else -> 10 }
}

// Hangneigung

/** Experiment „Hangneigung“ (wie `InclinometerView.swift`): Handy flach auf den Schnee legen, die App zeigt Winkel, Gefälle und Pistenfarbe. */
@Composable
fun InclinometerScreen() {
    val context = LocalContext.current
    val nav = navigator
    var held by remember { mutableStateOf(false) }
    var degrees by remember { mutableStateOf<Double?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val visible = rememberIsVisible()
    DisposableEffect(visible) {
        var smooth: List<Double>? = null
        var shown = 0.0
        val reader = LabSensorReader(context) { time, v ->
            if (held) return@LabSensorReader
            // Bei 50 Hz über etwa eine halbe Sekunde geglättet, angezeigt höchstens zehnmal je Sekunde.
            val g = smooth?.mapIndexed { i, old -> old + 0.15 * (v[i] - old) } ?: v
            smooth = g
            if (time - shown >= 0.1) { shown = time; degrees = Inclinometer.slopeDegrees(g[0], g[1], g[2]) }
        }
        if (visible) { reader.start(LabSensor.GRAVITY, 50); error = reader.error }
        onDispose { reader.stop() }
    }
    val percent = degrees?.let(Inclinometer::percent)
    val rating = percent?.let(Inclinometer::rating)
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Hangneigung", onBack = { nav.pop() })
        PageScroll(spacing = Spacing.m) {
            AppCard {
                Canvas(Modifier.fillMaxWidth().height(120.dp)) {
                    val drop = minOf(size.height, size.width * tan(Math.toRadians((degrees ?: 0.0).coerceIn(0.0, 80.0))).toFloat())
                    val slope = Path().apply { moveTo(0f, size.height - drop); lineTo(size.width, size.height); lineTo(0f, size.height); close() }
                    drawPath(slope, AppColors.snowShade)
                    drawPath(slope, AppColors.ink, style = Stroke(3.dp.toPx(), join = StrokeJoin.Round))
                }
                Text(degrees?.let { Format.decimal(it, 1) + "°" } ?: "–", style = AppText.hero, color = AppColors.textPrimary, modifier = Modifier.align(Alignment.CenterHorizontally))
                StatGrid(listOf("Gefälle" to (percent?.takeIf { it.isFinite() }?.let { Format.integer(it) + " %" } ?: "–"), "Wäre" to (rating?.title ?: "–")), columns = 2)
                if (rating != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    PisteDot(rating.color, 14.dp)
                    Footnote(rating.explanation)
                }
            }
            error?.let { Banner(it, AppColors.danger) }
            PrimaryButton(if (held) "Weiter messen" else "Wert festhalten", icon = if (held) Icons.Filled.PlayArrow else Icons.Filled.Pause) { held = !held }
            AppCard {
                SectionTitle("So geht's")
                Footnote("Lege das Handy flach auf den Schnee, am besten auf einen Skistock oder Ski in Falllinie. Der Wert gilt für die steilste Richtung, die Drehung des Handys auf dem Hang spielt keine Rolle.")
                Footnote("Pisten in Österreich: blau bis etwa 25 % Gefälle, rot bis 40 %, schwarz darüber. Die Einstufung hängt aber vom steilsten Stück ab, nicht von einer Stelle.")
            }
        }
    }
}

private val Inclinometer.Rating.title get() = when (this) { Inclinometer.Rating.BLUE -> "Blau"; Inclinometer.Rating.RED -> "Rot"; Inclinometer.Rating.BLACK -> "Schwarz" }
private val Inclinometer.Rating.color get() = when (this) { Inclinometer.Rating.BLUE -> AppColors.pisteBlue; Inclinometer.Rating.RED -> AppColors.pisteRed; Inclinometer.Rating.BLACK -> AppColors.pisteBlack }
private val Inclinometer.Rating.explanation get() = when (this) {
    Inclinometer.Rating.BLUE -> "Leicht: bis 25 % Gefälle"
    Inclinometer.Rating.RED -> "Mittel: 25–40 % Gefälle"
    Inclinometer.Rating.BLACK -> "Schwer: über 40 % Gefälle"
}

// Texte und Symbole der Sensoren

private val LabSensor.title: String get() = when (this) {
    LabSensor.ACCELERATION -> "Beschleunigung"
    LabSensor.LINEAR_ACCELERATION -> "Beschleunigung ohne g"
    LabSensor.GRAVITY -> "Schwerkraft"
    LabSensor.GYROSCOPE -> "Gyroskop"
    LabSensor.ATTITUDE -> "Lage"
    LabSensor.PRESSURE -> "Luftdruck"
    LabSensor.MAGNETOMETER -> "Magnetfeld"
    LabSensor.HEADING -> "Kompass"
    LabSensor.GPS -> "GPS"
    LabSensor.ALTITUDE_COMPARISON -> "Höhen-Vergleich"
}

private val LabSensor.icon: ImageVector get() = when (this) {
    LabSensor.ACCELERATION -> Icons.Filled.OpenWith
    LabSensor.LINEAR_ACCELERATION -> Icons.Filled.Vibration
    LabSensor.GRAVITY -> Icons.Filled.South
    LabSensor.GYROSCOPE -> Icons.Filled.Refresh
    LabSensor.ATTITUDE -> Icons.Filled.ScreenRotation
    LabSensor.PRESSURE -> Icons.Filled.Compress
    LabSensor.MAGNETOMETER -> Icons.Filled.Sensors
    LabSensor.HEADING -> Icons.Filled.Explore
    LabSensor.GPS -> Icons.Filled.GpsFixed
    LabSensor.ALTITUDE_COMPARISON -> Icons.AutoMirrored.Filled.ShowChart
}

/** Was der Sensor misst. */
private val LabSensor.summary: String get() = when (this) {
    LabSensor.ACCELERATION -> "Beschleunigungssensor roh, mit Erdanziehung (in Ruhe zeigt |a| ≈ 9,81 m/s²)."
    LabSensor.LINEAR_ACCELERATION -> "Beschleunigung ohne Erdanziehung (Android rechnet sie mit dem Gyroskop heraus). Stöße, Vibrationen, G-Kräfte."
    LabSensor.GRAVITY -> "Richtung der Erdanziehung relativ zum Handy. Daraus kommen Neigung und Hangwinkel."
    LabSensor.GYROSCOPE -> "Drehrate um die drei Achsen."
    LabSensor.ATTITUDE -> "Lage im Raum: Nicken, Rollen und Gieren (aus Beschleunigung und Gyroskop fusioniert)."
    LabSensor.PRESSURE -> "Luftdruck und die daraus berechnete relative Höhe seit Messbeginn. Sehr fein, driftet aber mit dem Wetter."
    LabSensor.MAGNETOMETER -> "Kalibriertes Magnetfeld (Erdmagnetfeld etwa 25–65 µT). Metall und Lifte stören es."
    LabSensor.HEADING -> "Himmelsrichtung, in die das Handy oben zeigt, magnetisch und geografisch."
    LabSensor.GPS -> "Tempo (Doppler), Höhe und Genauigkeit. Draußen mit freier Sicht zum Himmel messen."
    LabSensor.ALTITUDE_COMPARISON -> "GPS-Höhe und Barometer gleichzeitig. Zeigt, warum die Aufzeichnung das Barometer für Höhenmeter nimmt, wenn es eins gibt."
}

/** Wofür die Aufzeichnung den Sensor nutzt. */
private val LabSensor.usage: String get() = when (this) {
    LabSensor.ACCELERATION, LabSensor.LINEAR_ACCELERATION, LabSensor.GYROSCOPE, LabSensor.GRAVITY, LabSensor.ATTITUDE ->
        "Aufzeichnung: nur mit Technik-Analyse oder den Profilen „Technik“ und „Maximal“, weil die Bewegungssensoren dauerhaft Strom brauchen."
    LabSensor.PRESSURE -> "Aufzeichnung: immer, wenn eingeschaltet. Liefert Höhenmeter, Lift-Erkennung und weckt GPS aus der Auto-Pause. Fast stromlos."
    LabSensor.MAGNETOMETER, LabSensor.HEADING -> "Aufzeichnung: nicht genutzt. Bringt fürs Tracking nichts und wird von Liftstützen gestört."
    LabSensor.GPS -> "Aufzeichnung: immer. Position, Tempo und Strecke; die Genauigkeit regelt das Akku-Profil."
    LabSensor.ALTITUDE_COMPARISON -> "Aufzeichnung: Barometer für Änderungen, GPS-Höhe für den Bezug oder als Ersatz."
}
