package com.greg.skitracker.features.debug

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.FusedRunCSVExporter
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.fusion.FusionComparison
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.rememberPageScroll
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * Entwickler (wie `FusionCompareView.swift`): Variante A (Lage aus dem Rotationsvektor) gegen B (Gyroskop selbst
 * integriert) an echten Abfahrten vergleichen. Beide werden neu gerechnet und nicht gespeichert.
 */
@Composable
fun FusionCompareScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val all by c.store.days.collectAsState()
    val days by produceState<List<Pair<DayRecord, List<Pair<Int, Segment>>>>?>(null, all.size) {
        value = withContext(Dispatchers.IO) {
            all.filter { !it.isActive && c.fusion.hasRawData(it) }.take(20).map { d ->
                d to c.store.segments(d).withIndex().filter { it.value.kind == SegmentKind.RUN }.map { it.index to it.value }
            }
        }
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Fusion A/B", onBack = { nav.pop() })
        Column(Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            val list = days
            when {
                list == null -> Box(Modifier.fillMaxWidth().height(160.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
                list.isEmpty() -> Text(
                    "Noch keine Abfahrt mit Bewegungs-Rohdaten. Dafür mit dem Profil „Technik“ oder „Maximal“ aufzeichnen.",
                    fontSize = 15.sp, color = AppColors.textSecondary,
                )
                else -> for ((day, runs) in list) {
                    SectionTitle(Format.shortDay(day.startDate) + " · " + Format.time(day.startDate))
                    AppCard(padding = Spacing.m) {
                        for ((index, run) in runs) {
                            Row(
                                Modifier.fillMaxWidth().pressable { nav.push(Screen.FusionCompareDetail(day.id, index)) }.padding(vertical = Spacing.s),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(Format.time(run.start), Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                                Text(Format.duration(run.duration), fontSize = 15.sp, color = AppColors.textSecondary)
                                Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
                            }
                        }
                        if (runs.isEmpty()) Text("Keine Abfahrt an diesem Tag.", fontSize = 13.sp, color = AppColors.textSecondary)
                    }
                }
            }
        }
    }
}

private class CompareResult(val apple: FusedRun, val gyro: FusedRun, val comparison: FusionComparison?)

/** Eine Abfahrt mit beiden Varianten: Unterschied in Metern und Grad, beide als CSV. */
@Composable
fun FusionCompareDetailScreen(dayID: String, segmentIndex: Int) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val days by c.store.days.collectAsState()
    val day = days.firstOrNull { it.id == dayID }
    val status by c.fusion.status.collectAsState()
    val segment by produceState<Segment?>(null, day?.id) {
        value = day?.let { withContext(Dispatchers.IO) { c.store.segments(it).getOrNull(segmentIndex) } }
    }
    val outcome by produceState<Pair<Boolean, CompareResult?>>(false to null, segment) {
        val d = day ?: return@produceState
        val s = segment ?: return@produceState
        value = true to c.fusion.compareVariants(s, d)?.let { (a, b) -> CompareResult(a, b, FusionComparison.of(a, b)) }
    }
    val finished = outcome.first
    val result = outcome.second
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(segment?.let { "Abfahrt ${Format.time(it.start)}" } ?: "Fusion A/B", onBack = { nav.pop() })
        Column(Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            val r = result
            val cmp = r?.comparison
            when {
                r != null && cmp != null -> {
                    Text("Unterschied A − B", style = AppText.eyebrow, color = AppColors.textSecondary)
                    AppCard {
                        SectionTitle("Bahn")
                        ValueRow("Abstand Median", meters(cmp.horizontalMedian))
                        ValueRow("Abstand max.", meters(cmp.horizontalMax))
                        ValueRow("Höhe max.", meters(cmp.verticalMax))
                        ValueRow("Tempo RMS", Format.decimal(cmp.speedRMS, 2) + " m/s")
                    }
                    AppCard {
                        SectionTitle("Lage")
                        ValueRow("Neigung Median", degrees(cmp.tiltMedian))
                        ValueRow("Neigung max.", degrees(cmp.tiltMax))
                        ValueRow("Gier Median", degrees(cmp.yawMedian))
                        ValueRow("Gier max.", degrees(cmp.yawMax))
                    }
                    AppCard {
                        SectionTitle("Qualität A | B")
                        ValueRow("GPS abgelehnt", "${r.apple.quality.gpsRejected} | ${r.gyro.quality.gpsRejected}")
                        ValueRow("Notausgänge", "${r.apple.quality.gateEscapes ?: 0} | ${r.gyro.quality.gateEscapes ?: 0}")
                        ValueRow("Genauigkeit (Median, 1 σ)", meters(r.apple.quality.medianHorizontalSigma) + " | " + meters(r.gyro.quality.medianHorizontalSigma))
                    }
                    Text(
                        "${cmp.count} Messungen zur selben Zeit verglichen. A nimmt die Drehung aus dem Rotationsvektor des Systems, B integriert das " +
                            "Gyroskop selbst. Welche näher an der Wirklichkeit liegt, zeigt erst ein Vergleich mit einer bekannten Strecke oder einem Video.",
                        fontSize = 13.sp, color = AppColors.textSecondary,
                    )
                    SectionTitle("Export")
                    val s = segment!!
                    SecondaryButton("A (Rotationsvektor) als CSV", Modifier.fillMaxWidth(), Icons.Filled.Share) { share(context, r.apple, s, "A_Apple") }
                    SecondaryButton("B (Gyroskop) als CSV", Modifier.fillMaxWidth(), Icons.Filled.Share) { share(context, r.gyro, s, "B_Gyro") }
                }
                finished ->
                    Text(status.lastMessage ?: "Fusion nicht möglich", fontSize = 15.sp, color = AppColors.warning)
                else -> Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Rechnet A und B …", Modifier.weight(1f), color = AppColors.textPrimary)
                    CircularProgressIndicator(Modifier.size(22.dp), color = AppColors.cobalt, strokeWidth = 2.dp)
                }
            }
        }
    }
}

private fun meters(v: Double) = Format.decimal(v, 1) + " m"
private fun degrees(v: Double) = Format.decimal(v, 1) + "°"

private fun share(context: Context, run: FusedRun, segment: Segment, suffix: String) {
    val name = "Abfahrt_" + DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH-mm-ss")
        .format(Instant.ofEpochMilli((segment.start * 1000).toLong()).atZone(ZoneId.systemDefault()))
    val dir = File(context.cacheDir, "share").apply { mkdirs() }
    val file = File(dir, "${name}_$suffix.csv").also { it.writeBytes(FusedRunCSVExporter.export(run, name)) }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "text/csv"
        putExtra(Intent.EXTRA_STREAM, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, file.name).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
