package com.greg.skitracker.features.analysis

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.HelpOutline
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.greg.skitracker.app.container
import com.greg.skitracker.core.analysis.FusedRunCSVExporter
import com.greg.skitracker.core.analysis.FusedRunGPXExporter
import com.greg.skitracker.core.analysis.SpeedScale
import com.greg.skitracker.core.analysis.Turn
import com.greg.skitracker.core.analysis.TurnReport
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatGrid
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Datenquelle und Qualität der Bahn einer Abfahrt (wie `FusionSection.swift`): „GPS + Sensoren, geglättet“ oder
 * „nur GPS“, dazu Neu berechnen und Export (CSV, GPX) für den Vergleich am PC.
 */
@Composable
fun FusionSection(day: DayRecord, segment: Segment, fused: FusedRun?, onChange: () -> Unit) {
    val context = LocalContext.current
    val c = context.container
    val scope = rememberCoroutineScope()
    val status by c.fusion.status.collectAsState()
    var working by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val hasRaw = remember(day.id, status.revision) { c.fusion.hasRawData(day) }

    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        AppCard {
            SectionTitle("Bahn")
            if (fused != null) {
                val q = fused.quality
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("GPS + Sensoren, geglättet", color = AppColors.textPrimary, modifier = Modifier.weight(1f))
                    Text(
                        if (q.attitudeUncertain) "Lage unsicher" else "gut",
                        color = if (q.attitudeUncertain) AppColors.warning else AppColors.success,
                    )
                }
                StatGrid(
                    listOfNotNull(
                        "GPS angenommen" to "${q.gpsAccepted}" + if (q.gpsRejected > 0) " (${q.gpsRejected} abgelehnt)" else "",
                        "Genauigkeit" to "± ${Format.decimal(q.medianHorizontalSigma, 1)} m",
                        "Messrate" to "${q.imuRate.roundToInt()} Hz",
                        if (q.repositions.isNotEmpty()) "Umgesteckt" to "${q.repositions.size}×" else null,
                        q.baroUsable?.let { "Barometer genutzt" to "${(it * 100).roundToInt()} %" + if (it < 0.5) " (Höhe aus GPS)" else "" },
                    ),
                    columns = 2,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
                    for (exporter in listOf(FusedRunCSVExporter, FusedRunGPXExporter)) {
                        Row(
                            Modifier.clickable { scope.launch { shareExport(context, fused, segment, exporter.fileExtension) } }
                                .padding(vertical = Spacing.s),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(Icons.Filled.Share, null, tint = AppColors.accent, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(Spacing.xs))
                            Text("${exporter.fileExtension.uppercase()} exportieren", color = AppColors.accent)
                        }
                    }
                }
            } else {
                Row {
                    Text("Nur GPS", color = AppColors.textPrimary, modifier = Modifier.weight(1f))
                    Text(if (hasRaw) "noch nicht berechnet" else "keine Rohdaten", color = AppColors.textTertiary)
                }
            }
            if (hasRaw) {
                Row(
                    Modifier.fillMaxWidth().clickable(enabled = !working) {
                        scope.launch {
                            working = true
                            failed = !c.fusion.fuse(segment, day)
                            working = false
                            onChange()
                        }
                    }.padding(vertical = Spacing.s),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Filled.Refresh, null, tint = AppColors.accent, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(Spacing.xs))
                    Text(if (fused == null) "Fusion berechnen" else "Neu berechnen", color = AppColors.accent, modifier = Modifier.weight(1f))
                    if (working) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                }
                if (failed) Text(status.lastMessage ?: "Fusion nicht möglich", style = MaterialTheme.typography.bodySmall, color = AppColors.warning)
            }
        }
        Text(
            if (fused == null) "Mit den Profilen „Technik“ oder „Maximal“ speichert die App Bewegungs-Rohdaten und rechnet GPS, Beschleunigung, " +
                "Gyroskop und Barometer je Abfahrt zu einer geglätteten Bahn zusammen."
            else "Die Bahn ist aus GPS, Beschleunigung, Gyroskop und Barometer zusammengerechnet und vorwärts wie rückwärts geglättet. " +
                "„Lage unsicher“: die Richtung, in der das Handy in der Tasche steckt, war nicht eindeutig.",
            style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary, modifier = Modifier.padding(horizontal = Spacing.s),
        )
    }
}

private suspend fun shareExport(context: Context, run: FusedRun, segment: Segment, ext: String) {
    val name = "Abfahrt_" + DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH-mm-ss")
        .format(Instant.ofEpochMilli((segment.start * 1000).toLong()).atZone(ZoneId.systemDefault()))
    val file = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "share").apply { mkdirs() }
        val exporter = if (ext == "csv") FusedRunCSVExporter else FusedRunGPXExporter
        File(dir, "$name.$ext").also { it.writeBytes(exporter.export(run, name)) }
    }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = if (ext == "csv") "text/csv" else "application/gpx+xml"
        putExtra(Intent.EXTRA_STREAM, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, file.name).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** Farbe einer Kurvenlage auf der Tempo-Skala (0–60° ↔ 0–80 km/h). */
private fun leanColor(deg: Double) = Color(SpeedScale.argb(minOf(deg, MapTrack.LEAN_SCALE_MAX) / MapTrack.LEAN_SCALE_MAX * SpeedScale.maxKmh / 3.6))

/** Legende für die Einfärbung nach Kurvenlage. */
@Composable
fun LeanLegend() {
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
        Canvas(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp))) {
            val steps = 60
            val w = size.width / steps
            for (i in 0 until steps) drawRect(leanColor(60.0 * i / (steps - 1)), Offset(i * w, 0f), Size(w + 1, size.height))
        }
        Row {
            for ((i, deg) in listOf(0, 15, 30, 45, 60).withIndex()) {
                Text("$deg°", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
                if (i < 4) Spacer(Modifier.weight(1f))
            }
        }
        Text("Kurvenlage", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
    }
}

private fun deg(v: Double?) = v?.let { "${it.roundToInt()}°" } ?: "–"
private fun meters(v: Double?) = v?.let { "${it.roundToInt()} m" } ?: "–"
private fun secs(v: Double?) = v?.let { Format.decimal(it, 1) + " s" } ?: "–"

val TurnReport.Style.title: String
    get() = when (this) {
        TurnReport.Style.SHORT -> "Kurzschwung"
        TurnReport.Style.MEDIUM -> "Mittel"
        TurnReport.Style.LONG -> "Weitschwung"
        TurnReport.Style.MIXED -> "Gemischt"
    }

/**
 * Schwünge einer fusionierten Abfahrt (wie `TurnAnalysisSection`): Übersicht, Links/Rechts, Diagramm
 * (oben links, unten rechts, Breite = Dauer) und Liste. Antippen wählt einen Schwung, die Karte hebt ihn hervor.
 */
@Composable
fun TurnAnalysisSection(report: TurnReport, selection: Int?, onSelect: (Int?) -> Unit) {
    var showsAll by rememberSaveable { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        AppCard {
            SectionTitle("Schwünge (GPS + Sensoren, maßgeblich)")
            StatGrid(
                listOfNotNull(
                    "Anzahl" to "${report.turns.size} (${report.leftCount} L · ${report.rightCount} R)",
                    "Stil" to report.style.title,
                    "Rhythmus" to (report.rhythm?.let { "${it.roundToInt()} %" } ?: "–"),
                    "Stark aufgekantet" to "${(report.strongShare * 100).roundToInt()} % (ab 35°)",
                    "Ø Radius" to meters(report.averageRadius),
                    "Ø Dauer" to secs(report.averageDuration),
                    report.averageTerrainSlope?.let { "Ø Hang" to deg(it) },
                ),
                columns = 2,
            )
            SectionTitle("Links / Rechts")
            StatGrid(
                listOf(
                    "Kurvenlage" to "${deg(report.leftLean)} / ${deg(report.rightLean)}" + (symmetryText(report.leanSymmetry)?.let { "\n$it" } ?: ""),
                    "Radius" to "${meters(report.leftRadius)} / ${meters(report.rightRadius)}",
                    "Dauer" to "${secs(report.leftDuration)} / ${secs(report.rightDuration)}",
                ),
                columns = 3,
            )
            if (report.turns.isNotEmpty()) TurnChart(report.turns, selection, onSelect)
            selection?.let { i -> report.turns.firstOrNull { it.index == i } }?.let { TurnDetail(it) }
            Row(Modifier.fillMaxWidth().clickable { showsAll = !showsAll }.padding(vertical = Spacing.s)) {
                Text("Alle Schwünge", color = AppColors.textPrimary, modifier = Modifier.weight(1f))
                Text(if (showsAll) "▲" else "▼", color = AppColors.textTertiary)
            }
            if (showsAll) for (turn in report.turns) {
                TurnRow(turn, selection == turn.index) { onSelect(if (selection == turn.index) null else turn.index) }
            }
        }
        Text(
            "Aus der geglätteten Bahn: Kantenwechsel, wo die Kurve die Seite wechselt; Radius im Scheitel; Kurvenlage tan φ = v · ω / g " +
                "(mit Höhenmodell gegen die Hangneigung), Gegenprobe aus der Querkraft der Bewegungssensoren. Diese Werte gelten; die Live-Werte " +
                "auf „Heute“ sind eine Schätzung. Das Handy am Rumpf misst die Lage des Körpers, nicht den Kantwinkel der Ski. Werte gelten nur, " +
                "wenn das Handy fest am Körper sitzt (enge Brust- oder Hüfttasche) und in der Abfahrt nicht umgesteckt wird.",
            style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary, modifier = Modifier.padding(horizontal = Spacing.s),
        )
    }
}

private fun symmetryText(diff: Double?): String? {
    diff ?: return null
    if (abs(diff) < 2) return "ausgeglichen"
    return "${if (diff > 0) "links" else "rechts"} +${abs(diff).roundToInt()}°"
}

/** Balken je Schwung: Höhe = Kurvenlage (oben links, unten rechts), Breite = Dauer. */
@Composable
private fun TurnChart(turns: List<Turn>, selection: Int?, onSelect: (Int?) -> Unit) {
    val top = maxOf(turns.maxOf { it.peakLean }, 30.0)
    val t0 = turns.first().start
    val t1 = turns.last().end.coerceAtLeast(t0 + 1)
    Column {
        Canvas(
            Modifier.fillMaxWidth().height(160.dp).padding(top = Spacing.s).pointerInput(turns) {
                detectTapGestures { p ->
                    val t = t0 + p.x / size.width * (t1 - t0)
                    onSelect(turns.firstOrNull { t >= it.start && t <= it.end }?.index)
                }
            },
        ) {
            val mid = size.height / 2
            drawLine(AppColors.quiet.copy(alpha = 0.5f), Offset(0f, mid), Offset(size.width, mid), 1.dp.toPx())
            for (turn in turns) {
                val x0 = ((turn.start - t0) / (t1 - t0) * size.width).toFloat()
                val x1 = ((turn.end - t0) / (t1 - t0) * size.width).toFloat()
                val h = (turn.peakLean / top * mid).toFloat()
                val y = if (turn.direction == Turn.Direction.LEFT) mid - h else mid
                val alpha = if (selection == null || selection == turn.index) 1f else 0.35f
                drawRect(leanColor(turn.peakLean).copy(alpha = alpha), Offset(x0 + 0.5f, y), Size(maxOf(x1 - x0 - 1f, 1f), h))
            }
        }
        Row {
            Text("L ${top.roundToInt()}° oben · R unten", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text("${(t1 - t0).roundToInt()} s", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
        }
    }
}

@Composable
private fun TurnRow(turn: Turn, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = Spacing.xxs),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        Box(
            Modifier.size(28.dp).background(if (selected) AppColors.accent else AppColors.field, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Text("${turn.index}", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
                color = if (selected) Color.White else AppColors.textSecondary)
        }
        Icon(
            if (turn.direction == Turn.Direction.LEFT) Icons.AutoMirrored.Filled.KeyboardArrowLeft else Icons.AutoMirrored.Filled.KeyboardArrowRight,
            null, tint = AppColors.textSecondary, modifier = Modifier.size(18.dp),
        )
        Text("${turn.peakLean.roundToInt()}°", color = AppColors.textPrimary, modifier = Modifier.width(40.dp))
        Text("${turn.radius.roundToInt()} m", color = AppColors.textPrimary, modifier = Modifier.width(52.dp))
        Text(Format.decimal(turn.duration, 1) + " s", color = AppColors.textPrimary, modifier = Modifier.weight(1f))
        if (turn.uncertain) Icon(Icons.Filled.HelpOutline, "unsicher", tint = AppColors.warning, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun TurnDetail(turn: Turn) {
    SectionTitle("Schwung ${turn.index} · ${if (turn.direction == Turn.Direction.LEFT) "links" else "rechts"}")
    StatGrid(
        listOfNotNull(
            "Kurvenlage" to "${turn.peakLean.roundToInt()}° (Ø ${turn.meanLean.roundToInt()}°, Querkraft${if (turn.forceFromImu) " IMU" else ""} ${turn.forceLean.roundToInt()}°)",
            "Radius" to "${turn.radius.roundToInt()} m (kleinster ${turn.minRadius.roundToInt()} m)",
            "Dauer" to Format.decimal(turn.duration, 2) + " s (Kantenwechsel " + Format.decimal(turn.edgeChange, 2) + " s)",
            "Tempo" to "${Format.speed(turn.speedIn)} → ${Format.speed(turn.speedOut)}",
            "Last" to Format.decimal(turn.peakG, 1) + " g (Entlastung " + Format.decimal(turn.unloading, 2) + " g)",
            "Strecke" to "${Format.distance(turn.distance)} · ${turn.altitudeLoss.roundToInt()} m Höhe · Bahn ${turn.slope.roundToInt()}°",
            turn.terrainSlope?.let { "Hang" to "${it.roundToInt()}° (Gelände)" },
        ),
        columns = 2,
    )
}
