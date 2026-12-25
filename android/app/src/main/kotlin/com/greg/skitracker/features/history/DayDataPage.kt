package com.greg.skitracker.features.history

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import com.greg.skitracker.core.analysis.DayExport
import com.greg.skitracker.core.analysis.RecordingQuality
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.SegmentDetector
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.TileGrid
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.icon
import com.greg.skitracker.designsystem.title
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale
import kotlin.math.roundToInt

/** Tagesdetail → „Daten“ (wie `DayDataPage.swift`): wie gut die Messung war, Rohwerte je Abschnitt und Export. */
@Composable
fun DayDataPage(startDate: Double, points: List<TrackPoint>, segments: List<Segment>) {
    val context = LocalContext.current
    val quality by produceState<RecordingQuality?>(null, points, segments) {
        value = withContext(Dispatchers.Default) { RecordingQuality(points, segments) }
    }
    val topSpeeds by produceState(emptyList<com.greg.skitracker.core.analysis.TopSpeedCheck>(), points, segments) {
        value = withContext(Dispatchers.Default) { com.greg.skitracker.core.analysis.TopSpeedCheck.all(points, segments) }
    }
    val q = quality
    if (q == null) {
        Box(Modifier.fillMaxWidth().height(120.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
    } else {
        AppCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Messqualität", style = AppText.title, color = AppColors.textPrimary, modifier = Modifier.weight(1f))
                q.rating?.let { r ->
                    val fill = when (r) { RecordingQuality.Rating.GOOD -> AppColors.marker; RecordingQuality.Rating.FAIR -> AppColors.cobalt; RecordingQuality.Rating.POOR -> AppColors.warning }
                    Text(r.title, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = if (r == RecordingQuality.Rating.GOOD) AppColors.ink else androidx.compose.ui.graphics.Color.White,
                        modifier = Modifier.background(fill, CircleShape).padding(horizontal = Spacing.m, vertical = Spacing.xs))
                }
            }
            TileGrid(2, listOf(
                { m -> StatTile("GPS horizontal", meters(q.horizontal?.median), m, detail = range(q.horizontal)) },
                { m -> StatTile("GPS vertikal", meters(q.vertical?.median), m, detail = range(q.vertical)) },
                { m -> StatTile("Abdeckung Abfahrt", percent(q.runCoverage), m, detail = "Punkt alle ≤ 3 s") },
                { m -> StatTile("Abstand Abfahrt", seconds(q.runInterval?.median), m, detail = q.runInterval?.let { "95 % ≤ ${seconds(it.p95)}, max ${seconds(it.worst)}" }) },
                { m -> StatTile("GPS-Punkte", "${q.fixes}", m, detail = "dazu ${q.heldPoints} Stand-Punkte") },
                { m -> StatTile("Höhe aus GPS", percent(q.gpsAltitudeShare), m, detail = "Rest Barometer") },
            ))
            Text("Horizontal und vertikal: Median der von Android gemeldeten Genauigkeit.", fontSize = 12.sp, color = AppColors.textSecondary)
        }
        if (q.speedBins.isNotEmpty()) AppCard {
            Text("Zeit je Tempo", style = AppText.title, color = AppColors.textPrimary)
            val top = q.speedBins.maxOf { it.seconds }.coerceAtLeast(1.0)
            Row(Modifier.fillMaxWidth().height(150.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                for (b in q.speedBins) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.fillMaxWidth().height((120 * b.seconds / top).dp.coerceAtLeast(2.dp)).background(AppColors.violet, RoundedCornerShape(4.dp)))
                    Text("${b.from}", fontSize = 10.sp, color = AppColors.textTertiary)
                }
            }
            Text("ab km/h, nur Abfahrten; Balken = Minuten", fontSize = 12.sp, color = AppColors.textSecondary)
        }
        AppCard {
            Text("Lücken · ${if (q.gaps.isEmpty()) "keine" else "${q.gaps.size}"}", style = AppText.title, color = AppColors.textPrimary)
            if (q.gaps.isEmpty()) Text("In Abfahrten nie länger als 10 s ohne Punkt, sonst nie länger als 3 min.", fontSize = 13.sp, color = AppColors.textSecondary)
            for (gap in q.gaps.sortedByDescending { it.duration }.take(30)) Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(gap.kind.icon, null, tint = gap.kind.color, modifier = Modifier.width(24.dp))
                Text(Format.time(gap.start), Modifier.weight(1f), fontSize = 14.sp, color = AppColors.textPrimary)
                Text(Format.duration(gap.duration), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text(Format.distance(gap.distance), Modifier.width(72.dp), fontSize = 14.sp, color = AppColors.textSecondary)
            }
            Text("Ohne GPS-Punkt: in Abfahrten ab 10 s, im Lift und in Pausen ab 3 min (dort ist das GPS absichtlich gedrosselt). Rechts die Luftlinie.",
                fontSize = 12.sp, color = AppColors.textSecondary)
        }
    }
    if (topSpeeds.isNotEmpty()) TopSpeedTable(topSpeeds)
    AppCard {
        Text("Abschnitte roh · ${segments.size}", style = AppText.title, color = AppColors.textPrimary)
        Column(Modifier.horizontalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            val widths = listOf(28, 70, 64, 56, 64, 44, 44, 60, 52, 160)
            @Composable fun RowOf(cells: List<String>, bold: Boolean) = Row {
                cells.forEachIndexed { i, c -> Text(c, Modifier.width(widths[i].dp), fontSize = 12.sp, fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
                    color = if (bold) AppColors.textSecondary else AppColors.textPrimary, maxLines = 1) }
            }
            RowOf(listOf("#", "Art", "Start", "Dauer", "Strecke", "↑ m", "↓ m", "max km/h", "Punkte", "Zuordnung"), true)
            segments.forEachIndexed { i, s ->
                RowOf(listOf("${i + 1}", s.kind.title, Format.time(s.start), Format.duration(s.duration), Format.distance(s.distance),
                    "${s.ascent.roundToInt()}", "${s.descent.roundToInt()}", String.format(Locale.GERMANY, "%.1f", s.maxSpeed * 3.6), "${s.pointCount}",
                    s.matches.orEmpty().joinToString(" → ") { it.key?.substringAfterLast(':') ?: "–" }), false)
            }
        }
        Text("Erkennung Version ${SegmentDetector.VERSION}, Auswertung Version ${DayAnalyzer.VERSION}. Falsch erkannt? „Tag korrigieren“ im Menü oben rechts.",
            fontSize = 12.sp, color = AppColors.textSecondary)
    }
    val log = remember(startDate) { context.container.recordingLog.file(startDate) }
    if (log != null) {
        val nav = navigator
        AppCard(onClick = { nav.push(com.greg.skitracker.app.Screen.RecordingLog(log.name)) }) {
            Text("Protokoll dieses Tages", style = AppText.title, color = AppColors.textPrimary)
        }
    }
    AppCard {
        Text("Export", style = AppText.title, color = AppColors.textPrimary)
        for (format in DayExport.entries) Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(format.title, Modifier.weight(1f), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            TextButton(onClick = { share(context, format, startDate, points, segments) }) {
                Icon(Icons.Filled.Share, null, tint = AppColors.accentText)
                Spacer(Modifier.width(Spacing.xs))
                Text("Teilen", color = AppColors.accentText, fontWeight = FontWeight.Bold)
            }
        }
        Text("Die Dateien enthalten deinen genauen Weg mit Uhrzeit.", fontSize = 12.sp, color = AppColors.textSecondary)
    }
}

private fun share(context: Context, format: DayExport, startDate: Double, points: List<TrackPoint>, segments: List<Segment>) {
    val dir = File(context.cacheDir, "share").apply { mkdirs() }
    val file = File(dir, format.fileName(startDate))
    file.writeBytes(format.data(points, segments))
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = format.mime
        putExtra(Intent.EXTRA_STREAM, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, format.title).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

private fun meters(v: Double?) = v?.let { "± " + String.format(Locale.GERMANY, "%.1f", it) + " m" } ?: "–"
private fun seconds(v: Double?) = v?.let { String.format(Locale.GERMANY, "%.1f", it) + " s" } ?: "–"
private fun percent(v: Double?) = v?.let { "${(it * 100).roundToInt()} %" } ?: "–"
private fun range(s: RecordingQuality.Spread?) = s?.let { "95 % ≤ ${it.p95.roundToInt()} m, max ${it.worst.roundToInt()} m" }

/** Spitze jeder Abfahrt gegen die Orte geprüft (wie iOS 4.33). Aufklappbar. */
@Composable
private fun TopSpeedTable(checks: List<com.greg.skitracker.core.analysis.TopSpeedCheck>) {
    val odd = checks.count { it.verdict == com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.TOO_FAST }
    val confirmed = checks.count { it.verdict == com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.CONFIRMED }
    var open by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(false) }
    AppCard(onClick = { open = !open }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Spitze geprüft", style = AppText.title, color = AppColors.textPrimary, modifier = Modifier.weight(1f))
            Text(if (odd > 0) "$odd fraglich" else "$confirmed von ${checks.size} bestätigt", fontSize = 14.sp,
                color = if (odd > 0) AppColors.warning else AppColors.textSecondary)
        }
        if (open) {
            val widths = listOf(56, 64, 92, 80, 140)
            @Composable fun RowOf(cells: List<String>, bold: Boolean, last: androidx.compose.ui.graphics.Color = AppColors.textPrimary) = Row {
                cells.forEachIndexed { i, c -> Text(c, Modifier.width(widths[i].dp), fontSize = 12.sp, fontWeight = if (bold || i == 1) FontWeight.Bold else FontWeight.Normal,
                    color = if (bold) AppColors.textSecondary else if (i == 4) last else AppColors.textPrimary, maxLines = 1) }
            }
            Column(Modifier.horizontalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                RowOf(listOf("Abfahrt", "Spitze", "Doppler ± 3 s", "Orte ± 3 s", ""), true)
                for (c in checks) RowOf(listOf("${c.number}", kmh(c.topSpeed), kmh(c.doppler), kmh(c.positions), c.verdict.title), false, c.verdict.color)
            }
            Text("Alles in km/h. Das Tempo misst das GPS getrennt von den Orten. Passen beide um die Spitze zusammen, ist sie sehr wahrscheinlich echt. " +
                "Ausreißer unter etwa 20 km/h fallen dabei nicht auf.", fontSize = 12.sp, color = AppColors.textSecondary)
        }
    }
}

private fun kmh(v: Double?) = v?.let { String.format(Locale.GERMANY, "%.1f", it * 3.6) } ?: "–"

private val com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.title: String get() = when (this) {
    com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.CONFIRMED -> "✓ bestätigt"
    com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.TOO_FAST -> "⚠ fraglich, Orte ergeben weniger"
    com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.TOO_SLOW -> "Orte springen"
    com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.UNKNOWN -> "zu wenige Punkte"
}

private val com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.color get() = when (this) {
    com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.CONFIRMED -> AppColors.markerInk
    com.greg.skitracker.core.analysis.TopSpeedCheck.Verdict.TOO_FAST -> AppColors.warning
    else -> AppColors.textSecondary
}
