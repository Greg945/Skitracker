package com.greg.skitracker.features.history

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.core.analysis.points
import com.greg.skitracker.core.analysis.TurnReport
import com.greg.skitracker.core.analysis.TurnSegmentation
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.features.analysis.FusionSection
import com.greg.skitracker.features.analysis.LeanLegend
import com.greg.skitracker.features.analysis.TurnAnalysisSection
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.ElevationProfile
import com.greg.skitracker.core.analysis.MotionTechnique
import com.greg.skitracker.core.analysis.SpeedHeatmap
import com.greg.skitracker.core.analysis.SpeedScale
import com.greg.skitracker.core.analysis.TopSpeedSlope
import com.greg.skitracker.core.analysis.TurnAnalysis
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.isDownhillRide
import com.greg.skitracker.core.tracking.rideElevation
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.VerticalReanalysis
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.SegmentTimeline
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatGrid
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.designsystem.rememberPageScroll
import com.greg.skitracker.designsystem.title
import com.greg.skitracker.features.map.ResortMap
import com.greg.skitracker.features.today.SegmentRows
import com.greg.skitracker.features.today.selectionKey
import kotlin.math.abs
import kotlin.math.roundToInt

/** Punkte und Abschnitte eines Tages, im Hintergrund geladen. */
data class DayData(
    val day: DayRecord, val points: List<TrackPoint>, val segments: List<Segment>,
    /** Zeiten, in denen die Höhe aus dem GPS kam (Barometer reagierte nicht). */
    val altitudeSpans: List<VerticalReanalysis.Span> = emptyList(),
)

@Composable
fun rememberDayData(dayID: String): DayData? {
    val c = LocalContext.current.container
    val days by c.store.days.collectAsState()
    val day = days.firstOrNull { it.id == dayID }
    val data by produceState<DayData?>(null, day?.id, day?.segmentsVersion, day?.note, day?.edits) {
        value = day?.let { d ->
            withContext(Dispatchers.IO) {
                val vertical = c.store.analyzer.vertical(c.store.trimmedPoints(d))
                DayData(d, vertical.points, c.store.segments(d), vertical.spans)
            }
        }
    }
    return data
}

/** Eine Abfahrt oder Liftfahrt: Karte mit Heatmap, Höhenprofil, Kennzahlen, Technik (wie `SegmentDetailView`). */
@Composable
fun RunDetailScreen(dayID: String, segmentIndex: Int) {
    val c = LocalContext.current.container
    val nav = navigator
    val data = rememberDayData(dayID)
    val segment = data?.segments?.getOrNull(segmentIndex)
    val kindIndex = segment?.let { s -> data.segments.take(segmentIndex + 1).count { it.kind == s.kind } } ?: 0
    var cursor by remember(segmentIndex) { mutableStateOf<ElevationProfile.Sample?>(null) }
    val fusionStatus by c.fusion.status.collectAsState()
    var coloring by remember(segmentIndex) { mutableStateOf(MapTrack.Coloring.SPEED) }
    var selectedTurn by remember(segmentIndex) { mutableStateOf<Int?>(null) }
    var reload by remember { mutableStateOf(0) }
    // Fusionierte Bahn und Schwünge (nur Abfahrten eines beendeten Tages)
    val fusedData by produceState<Pair<FusedRun, TurnReport>?>(null, dayID, segmentIndex, fusionStatus.revision, reload, data?.day?.pointCount) {
        val d = data ?: return@produceState
        val seg = d.segments.getOrNull(segmentIndex)
        if (seg == null || seg.kind != SegmentKind.RUN || d.day.isActive) { value = null; return@produceState }
        value = withContext(Dispatchers.Default) {
            c.store.fusedRun(seg.start, seg.end, d.day)?.let { run ->
                run to TurnSegmentation.analyze(run, d.day.mode.trackingTuning.turns, c.terrain(d.day.resortID))
            }
        }
    }
    val fused = fusedData?.first
    val turnReport = fusedData?.second
    if (fused == null && coloring != MapTrack.Coloring.SPEED) { coloring = MapTrack.Coloring.SPEED; selectedTurn = null }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(segment?.let { "${it.kind.title} $kindIndex" } ?: "Fahrt", onBack = { nav.pop() })
        if (data == null || segment == null) return@Column
        val range = segment.startIndex..minOf(segment.endIndex, data.points.size - 1)
        val resort = c.resort(data.day.resortID) ?: c.defaultResort
        val isRun = segment.kind == SegmentKind.RUN
        val analysis = remember(dayID, segmentIndex, data.points.size) {
            val slice = data.points.subList(range.first, range.last + 1)
            RunAnalysis(
                samples = ElevationProfile.samples(data.points, range),
                fastest = if (isRun) SpeedHeatmap.fastestIndex(data.points, range) else null,
                turns = if (isRun) TurnAnalysis.analyze(slice) else null,
                motion = if (isRun) MotionTechnique.analyze(segment, data.points, data.day.mode.trackingTuning.motion) else null,
            )
        }
        val motion = remember(analysis.motion, fused) { fused?.let { analysis.motion?.refineJumps(it) } ?: analysis.motion }
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(horizontal = Spacing.l, vertical = Spacing.s),
            verticalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            val names = segment.matches?.mapNotNull { m -> m.key?.let { resort?.titleForGroup(it) } }?.distinct().orEmpty()
            if (names.isNotEmpty()) Text(names.joinToString(" → "), fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
            val comparison by produceState<com.greg.skitracker.core.analysis.PisteComparison?>(null, dayID, segmentIndex) {
                if (!isRun) return@produceState
                value = withContext(Dispatchers.Default) {
                    val days = c.store.allDays().filter { !it.isActive && it.mode == com.greg.skitracker.core.tracking.TrackingMode.SKI }
                    val inputs = days.map { com.greg.skitracker.core.analysis.DayInput(it.id, it.startDate, c.store.segments(it), it.maxAltitude) }
                    com.greg.skitracker.core.analysis.PisteComparison.of(segment, inputs)
                }
            }
            comparison?.let { cmp -> if (resort != null) PisteComparisonRow(cmp, resort.titleForGroup(cmp.key)) }
            val duel by produceState<com.greg.skitracker.core.analysis.RunDuel?>(null, comparison) {
                val cmp = comparison ?: return@produceState
                val other = cmp.bestOtherSegment ?: return@produceState
                value = withContext(Dispatchers.Default) {
                    val others = if (cmp.bestOtherDay == null || cmp.bestOtherDay == data.day.id) data.points
                    else c.store.day(cmp.bestOtherDay!!)?.let { c.store.points(it) } ?: return@withContext null
                    val a = segment.points(cmp.key, data.points)
                    val b = other.points(cmp.key, others)
                    if (a == null || b == null) null else com.greg.skitracker.core.analysis.RunDuel.of(a, b)
                        ?.takeIf { d -> d.samples.any { abs(it.gap) >= 1 } }   // praktisch gleich schnell: nichts zu zeigen
                }
            }
            val shownComparison = comparison
            duel?.let { d -> if (shownComparison != null) RunDuelCard(d, shownComparison.bestOtherDate) }
            if (resort != null) {
                Box(Modifier.fillMaxWidth().height(300.dp).clip(RoundedCornerShape(Radius.l))) {
                    ResortMap(
                        resort, Modifier.fillMaxSize(),
                        track = if (fused != null) {
                            val turn = selectedTurn?.let { i -> turnReport?.turns?.firstOrNull { it.index == i } }
                            MapTrack.fused(fused, turnReport?.leanTrack, coloring, turn?.let { it.startSample..it.endSample },
                                jumps = motion?.jumps.orEmpty(), topSpeed = segment.maxSpeed)
                        } else MapTrack(data.points, data.segments, data.day.pointCount, highlight = range, heatmap = isRun),
                        fitToTrack = true, embedded = true,
                        marker = cursor?.let { data.points.getOrNull(it.index)?.coordinate },
                        markerLabel = cursor?.let { Format.speed(it.speed) },
                        onSelect = { nav.push(Screen.Element(selectionKey(it))) },
                    )
                }
            }
            if (fused != null) {
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    listOf(MapTrack.Coloring.SPEED to "Tempo", MapTrack.Coloring.LEAN to "Kurvenlage").forEachIndexed { i, (value, label) ->
                        SegmentedButton(coloring == value, { coloring = value }, SegmentedButtonDefaults.itemShape(i, 2)) { Text(label) }
                    }
                }
            }
            if (isRun) { if (coloring == MapTrack.Coloring.LEAN && fused != null) LeanLegend() else SpeedLegend() }
            AppCard {
                SectionTitle("Höhenprofil")
                ElevationChart(analysis.samples, cursor, jumps = motion?.jumps?.map { it.index }.orEmpty()) { cursor = it }
                cursor?.let {
                    Text(
                        "${Format.speed(it.speed)} · ${Format.altitude(it.altitude)} · ${Format.distance(it.distance)}",
                        style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary,
                    )
                }
            }
            // Sprünge der Abfahrt, immer offen; ohne Bewegungsdaten gar keine Liste (wie iOS 4.6)
            motion?.let { m ->
                AppCard {
                    SectionTitle("Sprünge")
                    if (m.jumps.isEmpty()) Text("Keine erkannt.", style = MaterialTheme.typography.bodyMedium, color = AppColors.textSecondary)
                    m.jumps.forEachIndexed { k, j ->
                        val speed = data.points.getOrNull(j.index)?.speed
                        Row(
                            Modifier.fillMaxWidth().clickable { cursor = ElevationProfile.nearestToIndex(analysis.samples, j.index) }.padding(vertical = Spacing.xs),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text("Sprung ${k + 1} · ${Format.decimal(j.airtime, 1)} s", fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                                Text(
                                    listOfNotNull(
                                        "Höhe ≈ ${Format.decimal(j.height, 1)} m", "Weite ≈ ${Format.decimal(j.distance, 0)} m",
                                        j.landingG?.let { "Landung ${Format.decimal(it, 1)} G" }, speed?.let { Format.speed(it) },
                                    ).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
                                )
                            }
                            Text(Format.time(j.time), style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary)
                        }
                    }
                }
            }
            if (isRun && motion == null && analysis.samples.size > 2) Text(
                "Ohne Sprünge und Kurvenlage: Bei dieser Abfahrt waren die Bewegungssensoren aus (Akku-Sparer oder „Technik-Analyse“ aus).",
                style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
            )
            // Gefälle an der schnellsten Stelle (nur Abfahrten)
            val slope by produceState<TopSpeedSlope?>(null, segment, data.points.size) {
                value = withContext(Dispatchers.Default) { c.terrain(data.day.resortID)?.let { TopSpeedSlope.of(segment, data.points, it) } }
            }
            AppCard {
                SectionTitle("Kennzahlen")
                StatGrid(
                    listOfNotNull(
                        "Dauer" to Format.duration(segment.duration),
                        "Strecke" to Format.distance(segment.distance),
                        if (isRun) "Bergab" to Format.altitude(segment.descent) else (if (segment.isDownhillRide) "Talfahrt" else "Bergauf") to Format.altitude(segment.rideElevation),
                        "Höchsttempo" to Format.speed(segment.maxSpeed),
                        "Ø Tempo" to Format.speed(segment.averageSpeed),
                        "Start" to Format.time(segment.start),
                        segment.ascent.takeIf { isRun && it > 0 }?.let { "Gegenanstiege" to Format.altitude(it) },
                        slope?.let { "Gefälle bei der Spitze" to "${it.gradient.roundToInt()} %" },
                        slope?.let { "Spitze am Hang" to "≈ ${Format.speed(it.speed)}" },
                    ),
                    columns = 3,
                )
                if (slope != null) Text(
                    "Das GPS misst waagrecht, am Hang ist man etwas schneller: geschätzt aus dem Gefälle des Geländes. Das Höchsttempo bleibt der gemessene Wert.",
                    style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary,
                )
            }
            if (isRun && !data.day.isActive) {
                FusionSection(data.day, segment, fused) { reload++ }
                turnReport?.takeIf { it.turns.isNotEmpty() }?.let { r -> TurnAnalysisSection(r, selectedTurn) { selectedTurn = it } }
            }
            analysis.turns?.let { t ->
                AppCard {
                    SectionTitle("Kurven")
                    StatGrid(
                        listOfNotNull(
                            "Kurven" to "${t.turns}",
                            "pro 100 m" to Format.decimal(t.turnsPer100m, 1),
                            t.averageTurnLength?.let { "Ø Kurvenlänge" to Format.distance(it) },
                            t.rhythm?.let { "Rhythmus" to "${it.roundToInt()} %" },
                            t.averageWidth?.let { "Ø Breite" to Format.distance(it) },
                            "Gerade" to "${(t.straightShare * 100).roundToInt()} %",
                        ),
                        columns = 3,
                    )
                    Text("Stil: ${t.style.title}", color = AppColors.textSecondary)
                }
            }
            motion?.let { m ->
                AppCard {
                    SectionTitle("Technik")
                    StatGrid(
                        listOfNotNull(
                            "Max. Winkel" to "${m.maxLean.roundToInt()}°",
                            "Ø Winkel" to "${m.averageLean.roundToInt()}°",
                            "Carving" to "${(m.carvingShare * 100).roundToInt()} %",
                            "Max. G" to Format.decimal(m.maxG, 1) + " g",
                            "Sprünge" to "${m.jumps.size}",
                            m.longestJump?.let { "Längster" to Format.decimal(it.airtime, 1) + " s" },
                        ),
                        columns = 3,
                    )
                    m.sideBalance?.let { b ->
                        Text(
                            when {
                                b > 5 -> "Links kantest du deutlich stärker auf als rechts."
                                b < -5 -> "Rechts kantest du deutlich stärker auf als links."
                                else -> "Links und rechts ausgeglichen."
                            },
                            color = AppColors.textSecondary,
                        )
                    }
                }
            }
            Spacer(Modifier.height(Spacing.xl))
        }
    }
}

private data class RunAnalysis(
    val samples: List<ElevationProfile.Sample>,
    val fastest: Int?,
    val turns: TurnAnalysis?,
    val motion: MotionTechnique?,
)

/** Farbskala der Heatmap. */
@Composable
fun SpeedLegend() {
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
        Canvas(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp))) {
            val steps = 60
            val w = size.width / steps
            for (i in 0 until steps) {
                val kmh = SpeedScale.maxKmh * i / (steps - 1)
                drawRect(Color(SpeedScale.argb(kmh / 3.6)), topLeft = Offset(i * w, 0f), size = androidx.compose.ui.geometry.Size(w + 1, size.height))
            }
        }
        Row {
            Text("0 km/h", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text("${SpeedScale.maxKmh.roundToInt()}+ km/h", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
        }
    }
}

/** Höhenprofil über die Strecke, eingefärbt nach Tempo; Ziehen zeigt die Stelle auf der Karte. */
@Composable
fun ElevationChart(samples: List<ElevationProfile.Sample>, cursor: ElevationProfile.Sample?, jumps: List<Int> = emptyList(), onCursor: (ElevationProfile.Sample?) -> Unit) {
    if (samples.size < 2) {
        Text("Zu wenige Punkte", color = AppColors.textTertiary)
        return
    }
    val maxD = samples.last().distance.coerceAtLeast(1.0)
    val minA = samples.minOf { it.altitude }
    val maxA = samples.maxOf { it.altitude }.coerceAtLeast(minA + 1)
    Canvas(
        Modifier.fillMaxWidth().height(160.dp)
            .pointerInput(samples) {
                fun pick(x: Float) = ElevationProfile.nearest(samples, x / size.width * maxD)
                detectTapGestures { onCursor(pick(it.x)) }
            }
            .pointerInput(samples) {
                fun pick(x: Float) = ElevationProfile.nearest(samples, (x / size.width).coerceIn(0f, 1f) * maxD)
                detectDragGestures(onDragEnd = {}) { change, _ -> onCursor(pick(change.position.x)) }
            },
    ) {
        fun x(d: Double) = (d / maxD * size.width).toFloat()
        fun y(a: Double) = (size.height - (a - minA) / (maxA - minA) * size.height * 0.9 - size.height * 0.05).toFloat()
        val area = Path().apply {
            moveTo(0f, size.height)
            for (s in samples) lineTo(x(s.distance), y(s.altitude))
            lineTo(x(samples.last().distance), size.height)
            close()
        }
        drawPath(area, AppColors.accent.copy(alpha = 0.12f))
        for (i in 1 until samples.size) {
            val a = samples[i - 1]
            val b = samples[i]
            drawLine(Color(SpeedScale.argb(b.speed)), Offset(x(a.distance), y(a.altitude)), Offset(x(b.distance), y(b.altitude)), strokeWidth = 3.dp.toPx())
        }
        for (j in jumps) ElevationProfile.nearestToIndex(samples, j)?.let {
            drawCircle(AppColors.marker, 4.dp.toPx(), Offset(x(it.distance), y(it.altitude)))
            drawCircle(AppColors.ink, 4.dp.toPx(), Offset(x(it.distance), y(it.altitude)), style = Stroke(1.5.dp.toPx()))
        }
        cursor?.let {
            drawLine(AppColors.textSecondary, Offset(x(it.distance), 0f), Offset(x(it.distance), size.height), strokeWidth = 1.dp.toPx())
            drawCircle(Color(0xFF1C7ED6), 5.dp.toPx(), Offset(x(it.distance), y(it.altitude)))
            drawCircle(Color.White, 5.dp.toPx(), Offset(x(it.distance), y(it.altitude)), style = Stroke(2.dp.toPx()))
        }
    }
    Row {
        Text(Format.altitude(minA), style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
        Spacer(Modifier.weight(1f))
        Text("${Format.altitude(maxA)} · ${Format.distance(maxD)}", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
    }
}

/** „Deine schnellste von 6 Fahrten“ bzw. „0:12 hinter deiner Bestzeit“, auf derselben Piste (wie iOS). */
@Composable
fun PisteComparisonRow(c: com.greg.skitracker.core.analysis.PisteComparison, title: String) {
    val day = java.time.format.DateTimeFormatter.ofPattern("d. MMM yyyy", java.util.Locale.forLanguageTag("de-AT"))
        .format(java.time.Instant.ofEpochSecond(c.bestOtherDate.toLong()).atZone(java.time.ZoneId.systemDefault()))
    val detail = if (c.isBest) "${Format.duration(c.duration)}, bisher ${Format.duration(c.bestOther)} am $day"
    else "${Format.duration(c.duration)}, Platz ${c.rank} von ${c.count}. Bestzeit ${Format.duration(c.bestOther)} am $day"
    Row(
        Modifier.fillMaxWidth().background(if (c.isBest) AppColors.markerSoft else AppColors.cobaltSoft, RoundedCornerShape(Radius.m)).padding(Spacing.m),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Icon(if (c.isBest) Icons.Filled.EmojiEvents else Icons.Filled.Timer, null, tint = if (c.isBest) AppColors.ink else AppColors.accentText)
        Column(Modifier.weight(1f)) {
            Text(
                if (c.isBest) "Deine schnellste Fahrt auf $title" else "${Format.duration(c.gap)} hinter deiner Bestzeit auf $title",
                fontWeight = FontWeight.Bold, color = AppColors.textPrimary, style = MaterialTheme.typography.bodyMedium,
            )
            Text(detail, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
        }
    }
}
