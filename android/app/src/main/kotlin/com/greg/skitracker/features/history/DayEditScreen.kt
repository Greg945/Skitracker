package com.greg.skitracker.features.history

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ContentCut
import androidx.compose.material.icons.filled.Undo
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.RangeSlider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.DayEdits
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.isDownhillRide
import com.greg.skitracker.core.tracking.VerticalReanalysis
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.icon
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.title
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Skitag korrigieren (wie `DayEditView.swift`): Anfang und Ende abschneiden (Heimfahrt im Auto), Lift und Abfahrt
 * tauschen, ohne Barometer oder als Test beim Gehen neu berechnen. Die Aufzeichnung bleibt vollständig gespeichert, alles lässt sich zurücknehmen.
 */
@Composable
fun DayEditScreen(dayID: String) {
    val c = LocalContext.current.container
    val nav = navigator
    val day = remember(dayID) { c.store.day(dayID) }
    var edits by remember { mutableStateOf(DayEdits()) }
    var mode by remember { mutableStateOf(day?.mode ?: TrackingMode.SKI) }
    /** Punkte wie gespeichert */
    var stored by remember { mutableStateOf<List<TrackPoint>>(emptyList()) }
    /** Punkte mit der gewählten Höhenquelle, ungekürzt */
    var points by remember { mutableStateOf<List<TrackPoint>>(emptyList()) }
    var segments by remember { mutableStateOf<List<Segment>>(emptyList()) }
    var suggestion by remember { mutableStateOf<Double?>(null) }
    var range by remember { mutableStateOf(0f..1f) }
    var problem by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }

    val start = points.firstOrNull()?.timestamp ?: day?.startDate ?: 0.0
    val end = points.lastOrNull()?.timestamp ?: start
    fun date(share: Float) = start + (end - start) * share
    fun share(t: Double): Float = if (end > start) ((t - start) / (end - start)).coerceIn(0.0, 1.0).toFloat() else 0f

    LaunchedEffect(dayID) {
        val d = day ?: return@LaunchedEffect
        withContext(Dispatchers.Default) {
            val raw = c.store.storedPoints(d)
            val e = d.edits ?: DayEdits()
            val pts = VerticalReanalysis.analyze(e.applyAltitudeSource(raw)).points
            val all = c.store.analyzer(d.mode).analyze(pts).segments
            val resort = c.resort(d.resortID)
            val s = resort?.let { r -> DayEdits.suggestedEnd(pts, all) { r.manifest.contains(it) } }
            withContext(Dispatchers.Main) {
                edits = e; stored = raw; points = pts; segments = e.apply(all); suggestion = s
                range = (e.trimStart?.let { share(it) } ?: 0f)..(e.trimEnd?.let { share(it) } ?: 1f)
            }
        }
    }
    // share() hängt an den Punkten: nach dem Laden noch einmal setzen
    LaunchedEffect(points.size) {
        if (points.size >= 2) range = (edits.trimStart?.let { share(it) } ?: 0f)..(edits.trimEnd?.let { share(it) } ?: 1f)
    }

    suspend fun save(new: DayEdits) {
        val d = day ?: return
        saving = true
        val result = withContext(Dispatchers.Default) { runCatching { c.store.setEdits(new, d, mode) } }
        saving = false
        result.onSuccess { nav.pop() }.onFailure { problem = it.message ?: "Korrektur fehlgeschlagen." }
    }
    var pending by remember { mutableStateOf<DayEdits?>(null) }
    LaunchedEffect(pending) { pending?.let { save(it); pending = null } }
    // Höhe und Abschnitte mit der gewählten Höhenquelle und Art des Tages
    var recalcs by remember { mutableStateOf(0) }
    LaunchedEffect(recalcs) {
        if (recalcs == 0) return@LaunchedEffect
        val e = edits
        val m = mode
        val (pts, all) = withContext(Dispatchers.Default) {
            val p = VerticalReanalysis.analyze(e.applyAltitudeSource(stored)).points
            p to c.store.analyzer(m).analyze(p).segments
        }
        points = pts; segments = e.apply(all)
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Tag korrigieren", onBack = { nav.pop() }) {
            TextButton(enabled = points.size >= 2 && !saving, onClick = {
                pending = edits.copy(
                    trimStart = if (range.start > 0.0005f) date(range.start) else null,
                    trimEnd = if (range.endInclusive < 0.9995f) date(range.endInclusive) else null,
                )
            }) { Text("Sichern", fontWeight = FontWeight.Bold, color = AppColors.cobalt) }
        }
        if (points.size < 2) {
            Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            return@Column
        }
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Spacing.l),
            verticalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            SectionTitle("Was zum Skitag gehört")
            AppCard(padding = Spacing.m) {
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    Profile(points, range, ::share)
                    Row {
                        Text("Anfang ${Format.time(date(range.start))}", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                        Spacer(Modifier.weight(1f))
                        Text("Ende ${Format.time(date(range.endInclusive))}", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                    }
                    RangeSlider(
                        value = range, onValueChange = { if (it.endInclusive - it.start >= 0.01f) range = it },
                        colors = SliderDefaults.colors(thumbColor = AppColors.cobalt, activeTrackColor = AppColors.cobalt),
                    )
                    Text("Das Graue zählt nicht mit.", fontSize = 12.sp, color = AppColors.textSecondary)
                }
            }
            val s = suggestion
            if (s != null && share(s) < range.endInclusive) {
                SecondaryButton("Heimfahrt ab ${Format.time(s)} abschneiden", icon = Icons.Filled.ContentCut) {
                    range = range.start..maxOf(share(s), range.start + 0.01f)
                }
            }
            SectionTitle("Falsch erkannt?")
            AppCard(padding = Spacing.m) {
                Column {
                    val rows = segments.filter { it.kind in EDITABLE && it.duration >= 60 }
                    if (rows.isEmpty()) Text("Keine Abschnitte ab 1 Minute.", fontSize = 14.sp, color = AppColors.textSecondary)
                    for (seg in rows) {
                        val outside = seg.end < date(range.start) || seg.start > date(range.endInclusive)
                        SegmentRow(seg, outside) { kind ->
                            edits = edits.setKind(kind, seg.start, seg.end)
                            segments = edits.apply(segments)
                        }
                    }
                    Text("Antippen und die richtige Art wählen.", Modifier.padding(top = Spacing.s), fontSize = 12.sp, color = AppColors.textSecondary)
                }
            }
            SectionTitle("Neu berechnen")
            AppCard(padding = Spacing.m) {
                Column {
                    if (DayEdits.hasGpsAltitude(stored)) {
                        SwitchLine("Höhe nur aus dem GPS", edits.usesGpsAltitudeOnly) { on ->
                            edits = edits.copy(gpsAltitudeOnly = if (on) true else null); recalcs++
                        }
                    }
                    SwitchLine("Test beim Gehen", mode == TrackingMode.WALKING_TEST) { on ->
                        mode = if (on) TrackingMode.WALKING_TEST else TrackingMode.SKI; recalcs++
                    }
                    Text(
                        "„Höhe nur aus dem GPS“ rechnet den Tag, als hätte es kein Barometer gegeben. Ein Test beim Gehen zählt nicht in Statistik und Rekorden.",
                        Modifier.padding(top = Spacing.s), fontSize = 12.sp, color = AppColors.textSecondary,
                    )
                }
            }
            if (day?.edits?.isEmpty == false) {
                SecondaryButton("Alle Korrekturen zurücknehmen", icon = Icons.Filled.Undo, tint = AppColors.danger) { pending = DayEdits() }
            }
            problem?.let { Banner(it, AppColors.danger) }
            PrimaryButton("Sichern", icon = Icons.Filled.Check, enabled = !saving) {
                pending = edits.copy(
                    trimStart = if (range.start > 0.0005f) date(range.start) else null,
                    trimEnd = if (range.endInclusive < 0.9995f) date(range.endInclusive) else null,
                )
            }
        }
    }
}

@Composable
private fun SwitchLine(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
        Switch(checked, onChange, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.cobalt))
    }
}

private val EDITABLE = setOf(SegmentKind.RUN, SegmentKind.LIFT, SegmentKind.WALK, SegmentKind.OTHER)
private val CHOICES = listOf(SegmentKind.RUN, SegmentKind.LIFT, SegmentKind.PAUSE, SegmentKind.WALK)

/** Höhe über der Zeit; was wegfällt, ist grau. */
@Composable
private fun Profile(points: List<TrackPoint>, range: ClosedFloatingPointRange<Float>, share: (Double) -> Float) {
    val shown = remember(points) {
        val step = maxOf(1, points.size / 300)
        (points.indices step step).map { points[it] }
    }
    val pause = AppColors.pause
    val cobalt = AppColors.cobalt
    Canvas(Modifier.fillMaxWidth().height(90.dp).clipToBounds()) {
        if (shown.size < 2) return@Canvas
        val lo = shown.minOf { it.altitude }
        val hi = shown.maxOf { it.altitude }
        val path = Path()
        shown.forEachIndexed { i, p ->
            val q = Offset(size.width * share(p.timestamp), (4 + (1 - (p.altitude - lo) / maxOf(hi - lo, 20.0)) * (size.height - 8)).toFloat())
            if (i == 0) path.moveTo(q.x, q.y) else path.lineTo(q.x, q.y)
        }
        drawPath(path, pause, style = Stroke(2.dp.toPx()))
        clipRect(left = size.width * range.start, right = size.width * range.endInclusive) {
            drawPath(path, cobalt, style = Stroke(3.dp.toPx()))
        }
    }
}

@Composable
private fun SegmentRow(s: Segment, outside: Boolean, onPick: (SegmentKind) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(Modifier.alpha(if (outside) 0.35f else 1f)) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 44.dp).then(if (outside) Modifier else Modifier.pressable { open = true }),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            Icon(s.kind.icon, null, tint = s.kind.color, modifier = Modifier.width(26.dp))
            Text(s.kind.title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            val amount = if (s.kind == SegmentKind.LIFT && !s.isDownhillRide) "↑ ${Format.altitude(s.ascent)}" else "↓ ${Format.altitude(s.descent)}"
            Text("${Format.time(s.start)} · $amount", fontSize = 14.sp, color = AppColors.textSecondary)
            Icon(Icons.Filled.UnfoldMore, null, tint = AppColors.textTertiary, modifier = Modifier.size(16.dp))
        }
        DropdownMenu(open, { open = false }) {
            for (kind in CHOICES) DropdownMenuItem(
                text = { Text(kind.title) },
                leadingIcon = { if (kind == s.kind) Icon(Icons.Filled.Check, null) },
                onClick = { open = false; onPick(kind) },
            )
        }
    }
}
