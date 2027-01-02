package com.greg.skitracker.features.history

import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.foundation.layout.heightIn
import com.greg.skitracker.core.analysis.DayJumps
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.CallMade
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Architecture
import androidx.compose.material.icons.filled.AddAPhoto
import androidx.compose.material.icons.filled.ArrowOutward
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCut
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.Gesture
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.SouthEast
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.material.icons.filled.Workspaces
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.DayRelief
import com.greg.skitracker.core.analysis.MotionTechnique
import com.greg.skitracker.core.analysis.TurnAnalysis
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.VerticalReanalysis
import com.greg.skitracker.core.tracking.isDownhillRide
import com.greg.skitracker.core.tracking.rideElevation
import com.greg.skitracker.designsystem.AlpineScene
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.DayReliefView
import com.greg.skitracker.designsystem.DayTiles
import com.greg.skitracker.designsystem.Doodle
import com.greg.skitracker.designsystem.DoodleKind
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.MiniChart
import com.greg.skitracker.designsystem.PisteDot
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.RunsBarChart
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.SegmentTabs
import com.greg.skitracker.designsystem.SegmentTimeline
import com.greg.skitracker.designsystem.SketchNote
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.Sticker
import com.greg.skitracker.designsystem.TabOption
import com.greg.skitracker.designsystem.TileGrid
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.icon
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.rememberPageScroll
import com.greg.skitracker.designsystem.title
import com.greg.skitracker.features.map.ResortMap
import com.greg.skitracker.features.today.selectionKey
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

private enum class DayPage { DAY, RIDES, DATA }

/** Unter „Fahrten“: was als Karten darunter steht. */
private enum class RidesPart { RUNS, TURNS, JUMPS, AREA }

/** Höhe des Blatts als Anteil des Bildschirms. */
private val DETENTS = listOf(0.30f, 0.58f, 0.90f)

/**
 * Ein Skitag (wie `DayDetailView.swift`): Karte bildschirmfüllend mit dem Track, darüber ein ziehbares Blatt
 * (30 % / 58 % / 90 %) mit Unter-Tabs Tag · Fahrten (Abfahrten, Schwünge, Sprünge, Pisten). Eine gewählte Abfahrt
 * wird auf der Karte als Heatmap hervorgehoben und schwebt oben als Karte mit Höhenprofil und vier Werten.
 */
@Composable
fun DayDetailScreen(dayID: String) {
    val c = LocalContext.current.container
    val nav = navigator
    val data = rememberDayData(dayID)
    var page by rememberSaveable { mutableStateOf(DayPage.DAY) }
    var part by rememberSaveable { mutableStateOf(RidesPart.RUNS) }
    var detent by rememberSaveable { mutableStateOf(1) }
    var detentBefore by rememberSaveable { mutableStateOf<Int?>(null) }
    var selectedRun by rememberSaveable { mutableStateOf<Int?>(null) }
    /** Im Höhenverlauf gewählter Punkt, auf der Karte markiert */
    var profileIndex by remember { mutableStateOf<Int?>(null) }
    /** Auf der Karte angetippte Piste; ihr Blatt liegt über dem Tagesblatt. */
    var element by rememberSaveable { mutableStateOf<String?>(null) }
    var elementMarker by remember { mutableStateOf<com.greg.skitracker.core.domain.GeoPoint?>(null) }
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var editNote by remember { mutableStateOf(false) }
    val day = data?.day
    val segments = data?.segments
    val summary = remember(segments) { segments?.let { DaySummary(it) } }
    val runs = summary?.runs.orEmpty()
    val resort = day?.let { c.resort(it.resortID) } ?: c.defaultResort
    fun openRun(i: Int) {
        val seg = runs.getOrNull(i) ?: return
        val index = segments!!.indexOf(seg)
        if (index >= 0) nav.push(Screen.RunDetail(dayID, index))
    }
    fun selectRun(i: Int) { selectedRun = i; detent = 0 }
    val pickPhotos = rememberPhotoPicker(dayID, day?.startDate)

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val full = maxHeight
        var headerHeight by remember { mutableIntStateOf(0) }
        // Karte
        if (resort != null && data != null && data.points.size >= 2) {
            val highlight = selectedRun?.let { runs.getOrNull(it) }?.let { it.startIndex..it.endIndex }
            ResortMap(
                resort, Modifier.fillMaxSize(),
                track = MapTrack(data.points, data.segments, data.points.size + (highlight?.first ?: -1) * 31, highlight = highlight, heatmap = highlight != null,
                    topSpeed = if (highlight == null) data.day.maxSpeed else null),
                fitToTrack = true,
                coveredBottom = DETENTS[detent],
                marker = elementMarker ?: profileIndex?.let { data.points.getOrNull(it)?.coordinate },
                markerLabel = if (elementMarker != null) null else profileIndex?.let { data.points.getOrNull(it) }?.let { Format.speed(it.speed) },
                overlays = com.greg.skitracker.core.map.MapOverlays(
                    highlight = remember(element, resort) { element?.let { com.greg.skitracker.core.map.MapHighlight.of(it, resort) } },
                ),
                onSelect = { element = selectionKey(it) },
                compassTop = headerHeight,
            )
        } else {
            AlpineScene(Modifier.fillMaxSize(), showRun = true, fadeToPage = false)
        }
        // Kopf über der Karte
        Column(Modifier.fillMaxWidth().onSizeChanged { headerHeight = it.height }.statusBarsPadding().padding(horizontal = Spacing.m, vertical = Spacing.s), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                RoundIconButton(Icons.AutoMirrored.Filled.ArrowBack, "Zurück", { nav.pop() }, size = 40.dp)
                Spacer(Modifier.weight(1f))
                RoundIconButton(Icons.Filled.Share, "Teilen", { nav.push(Screen.ShareDay(dayID)) }, size = 40.dp)
                Box {
                    RoundIconButton(Icons.Filled.MoreVert, "Mehr", { menu = true }, size = 40.dp)
                    DropdownMenu(menu, { menu = false }) {
                        DropdownMenuItem(text = { Text("Tag korrigieren") }, leadingIcon = { Icon(Icons.Filled.ContentCut, null) }, onClick = { menu = false; nav.push(Screen.DayEdit(dayID)) })
                        DropdownMenuItem(text = { Text("Notiz bearbeiten") }, leadingIcon = { Icon(Icons.Filled.Edit, null) }, onClick = { menu = false; editNote = true })
                        DropdownMenuItem(text = { Text("Fotos hinzufügen") }, leadingIcon = { Icon(Icons.Filled.AddAPhoto, null) }, onClick = { menu = false; pickPhotos() })
                        DropdownMenuItem(text = { Text("Skitag löschen", color = AppColors.danger) }, leadingIcon = { Icon(Icons.Filled.Delete, null, tint = AppColors.danger) }, onClick = { menu = false; confirmDelete = true })
                    }
                }
            }
            val sel = selectedRun
            if (sel != null && data != null && sel in runs.indices) {
                RunFloatCard(sel + 1, runs.size, runs[sel], data.points, resort,
                    onStep = { d -> selectedRun = (sel + d).coerceIn(0, runs.size - 1) },
                    onOpen = { openRun(sel) }, onClose = { selectedRun = null })
            }
        }
        // Blatt
        DayPanel(
            full, detent, { detent = it }, Modifier.align(Alignment.BottomCenter),
            header = {
                if (day != null) PanelHeader(day, data.points.size > 2, { nav.push(Screen.DayReplay(dayID)) }) { detent = 2 }
                SegmentTabs(
                    page,
                    listOf(
                        TabOption(DayPage.DAY, "Tag"), TabOption(DayPage.RIDES, "Fahrten"), TabOption(DayPage.DATA, "Daten"),
                    ),
                    { page = it },
                )
            },
        ) {
            Column(
                Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberPageScroll()).padding(horizontal = Spacing.l).padding(top = Spacing.s, bottom = Spacing.xxl).navigationBarsPadding(),
                verticalArrangement = Arrangement.spacedBy(Spacing.l),
            ) {
                if (data == null || summary == null) {
                    Box(Modifier.fillMaxWidth().height(160.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
                } else when (page) {
                    DayPage.DAY -> Overview(data, summary, resort, selectedRun, { selectedRun = it; profileIndex = null }, ::openRun, profileIndex, { profileIndex = it }) { page = DayPage.RIDES; part = RidesPart.RUNS }
                    DayPage.RIDES -> {
                        GroupPicker(part, listOf(RidesPart.RUNS to "Abfahrten", RidesPart.TURNS to "Schwünge", RidesPart.JUMPS to "Sprünge", RidesPart.AREA to "Pisten"), { part = it })
                        when (part) {
                            RidesPart.RUNS -> RunsCards(data, summary, resort) { index -> nav.push(Screen.RunDetail(dayID, index)) }
                            RidesPart.TURNS -> TurnsPage(data.points, runs, ::selectRun)
                            RidesPart.JUMPS -> JumpsPage(data.points, runs, ::selectRun)
                            RidesPart.AREA -> AreaPage(summary, resort) { nav.push(Screen.Element(it)) }
                        }
                    }
                    DayPage.DATA -> DayDataPage(data.day.startDate, data.points, data.segments)
                }
            }
        }
        // Solange das Pistenblatt offen ist, macht das Tagesblatt der Karte Platz; danach ist es wieder so groß wie vorher.
        LaunchedEffect(element != null) {
            if (element != null && detentBefore == null) { detentBefore = detent; detent = 0 }
            else if (element == null) detentBefore?.let { detent = it; detentBefore = null }
        }
        com.greg.skitracker.features.map.ElementSheet(element, { element = null; elementMarker = null }) { elementMarker = it }
    }

    if (confirmDelete && data != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Skitag löschen?") },
            text = { Text("Alle Fahrten, Trackpunkte und Fotos dieses Tages werden gelöscht. Das lässt sich nicht rückgängig machen (außer über ein Backup).") },
            confirmButton = { TextButton(onClick = { confirmDelete = false; nav.pop(); c.store.delete(data.day) }) { Text("Löschen", color = AppColors.danger) } },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Abbrechen") } },
        )
    }
    if (editNote && data != null) {
        var text by remember { mutableStateOf(data.day.note ?: "") }
        AlertDialog(
            onDismissRequest = { editNote = false },
            title = { Text("Notiz") },
            text = { OutlinedTextField(text, { text = it }, placeholder = { Text("z. B. Pulvertag mit Anna") }) },
            confirmButton = { TextButton(onClick = { editNote = false; c.store.setNote(data.day, text) }) { Text("Sichern") } },
            dismissButton = { TextButton(onClick = { editNote = false }) { Text("Abbrechen") } },
        )
    }
}

private val deAT = Locale.forLanguageTag("de-AT")
private fun zoned(t: Double) = Instant.ofEpochMilli((t * 1000).toLong()).atZone(ZoneId.systemDefault())

/**
 * Das Tagesblatt mit Griff. Eine eigene Ansicht, weil sich beim Ziehen nur die Höhe ändert: Karte, Zahlen und Diagramme
 * darin werden dabei nicht neu gerechnet.
 */
@Composable
private fun DayPanel(
    full: Dp, detent: Int, onDetent: (Int) -> Unit, modifier: Modifier,
    header: @Composable () -> Unit, content: @Composable ColumnScope.() -> Unit,
) {
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    var drag by remember { mutableFloatStateOf(0f) }
    val base = full * DETENTS[detent]
    val target = with(density) { (base.toPx() - drag).toDp() }.coerceIn(full * 0.18f, full * 0.95f)
    val height by animateDpAsState(target, if (drag == 0f) spring(dampingRatio = 0.75f, stiffness = Spring.StiffnessMediumLow) else spring(stiffness = Spring.StiffnessHigh), label = "panel")
    val shape = RoundedCornerShape(topStart = Radius.xl, topEnd = Radius.xl)
    Column(
        modifier.fillMaxWidth().height(height)
            .background(AppColors.page, shape).border(Sticker.border, AppColors.outline, shape),
    ) {
        Column(
            Modifier.fillMaxWidth().pointerInput(full, detent) {
                detectVerticalDragGestures(
                    onDragEnd = {
                        val px = full.toPx()
                        val now = DETENTS[detent] * px - drag
                        val next = DETENTS.indices.minBy { abs(DETENTS[it] * px - now) }
                        if (next != detent) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onDetent(next)
                        drag = 0f
                    },
                    onDragCancel = { drag = 0f },
                ) { _, dy -> drag += dy }
            },
            verticalArrangement = Arrangement.spacedBy(Spacing.s),
        ) {
            Box(Modifier.fillMaxWidth().padding(top = Spacing.s), contentAlignment = Alignment.Center) {
                Box(Modifier.size(width = 44.dp, height = 5.dp).background(AppColors.ink, CircleShape))
            }
            header()
        }
        content()
    }
}

@Composable
private fun PanelHeader(day: DayRecord, canReplay: Boolean, onReplay: () -> Unit, onExpand: () -> Unit) {
    Row(Modifier.padding(horizontal = Spacing.l), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Column(Modifier.weight(1f)) {
            Text(DateTimeFormatter.ofPattern("EEEE, d. MMMM", deAT).format(zoned(day.startDate)), fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary, maxLines = 1)
            Text(
                "${Format.time(day.startDate)}–${Format.time(day.endDate ?: day.startDate)}" +
                    (if (day.mode == TrackingMode.WALKING_TEST) " · Test beim Gehen" else ""),
                fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1,
            )
        }
        if (canReplay) RoundIconButton(Icons.Filled.PlayArrow, "Tag abspielen", onReplay, dark = true, size = 40.dp)
        RoundIconButton(Icons.Filled.ArrowOutward, "Blatt groß", onExpand, size = 40.dp)
    }
}

// MARK: Übersicht

@Composable
private fun Overview(
    data: DayData, summary: DaySummary, resort: Resort?, selected: Int?, onSelect: (Int?) -> Unit, onOpen: (Int) -> Unit,
    profileIndex: Int?, onProfile: (Int?) -> Unit, onOpenRuns: () -> Unit,
) {
    val day = data.day
    day.note?.let { Text(it, fontSize = 15.sp, color = AppColors.textSecondary) }
    DayPhotoStrip(day.id) { com.greg.skitracker.core.store.DayPhotos.place(it, data.segments, data.points, resort) }
    Row(verticalAlignment = Alignment.Bottom) {
        Column(Modifier.weight(1f)) {
            BigNumber(formatted = Format.altitude(day.descent), style = AppText.hero)
            Text(resort?.let { "bergab in ${it.manifest.name}" } ?: "bergab", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        Column(horizontalAlignment = Alignment.End) {
            Text("${summary.runs.size}", fontSize = 34.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.ink)
            Text("Abfahrten", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
        }
    }
    // Einordnung im Winter (wie iOS 4.36)
    val store = LocalContext.current.container.store
    val standing = remember(day) {
        if (day.mode != com.greg.skitracker.core.tracking.TrackingMode.SKI) null else {
            val season = com.greg.skitracker.core.analysis.SkiSeason.containing(day.startDate)
            val others = store.allDays().filter { it.id != day.id && !it.isActive && it.mode == com.greg.skitracker.core.tracking.TrackingMode.SKI &&
                com.greg.skitracker.core.analysis.SkiSeason.containing(it.startDate) == season }
            com.greg.skitracker.core.analysis.DayStanding.of(day.descent, others.map { it.descent })
        }
    }
    standing?.let { Text((if (it.rank == 1) "🏆 " else "") + it.text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
        color = if (it.rank == 1) AppColors.markerInk else AppColors.textSecondary) }
    val relief = remember(data) { if (data.points.size > 2) DayRelief.samples(data.points, data.segments) else DayRelief.samples(data.segments) }
    if (relief.size > 1) DayReliefView(relief, Modifier.fillMaxWidth().height(90.dp), lineWidth = 2.5.dp)
    DayTiles(data.segments, day.distance, day.descent, day.maxSpeed, onOpenRuns = onOpenRuns)
    if (summary.runs.size > 1) {
        AppCard { RunsBarChart(summary.runs, resort, selected, onSelect, title = "Höhenmeter", onOpen = onOpen) }
    }
    if (data.segments.isNotEmpty()) {
        val kinds = SegmentKind.entries.filter { summary.time(it) > 0 }
        AppCard {
            Text("Tagesablauf", style = AppText.eyebrow, color = AppColors.textPrimary)
            SegmentTimeline(data.segments)
            TileGrid(3, kinds.map { k -> { m: Modifier -> StatTile(k.title, Format.hoursMinutes(summary.time(k)), m, icon = k.icon, tint = k.color) } })
        }
    }
    val dayJumps by produceState(DayJumps(), data) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { DayJumps.of(summary.runs, data.points, day.mode.trackingTuning.motion) }
    }
    if (!dayJumps.isEmpty) DayJumpsCard(dayJumps, onOpen)
    val c = LocalContext.current.container
    val toRate = remember(day.id, data.segments) {
        if (day.mode == TrackingMode.SKI) com.greg.skitracker.features.ratings.unratedPistes(data.segments, c) else emptyList()
    }
    if (toRate.isNotEmpty()) com.greg.skitracker.features.ratings.RatePistesCard(toRate)
    if (day.edits?.isEmpty == false) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        Icon(Icons.Filled.ContentCut, null, Modifier.size(14.dp), tint = AppColors.textSecondary)
        Text("Von Hand korrigiert", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
    }
    if (data.points.size > 2) {
        AppCard {
            Text("Höhenverlauf", style = AppText.eyebrow, color = AppColors.textPrimary)
            Row {
                Text(Format.altitude(day.maxAltitude), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
                Spacer(Modifier.weight(1f))
                Text("höchster Punkt", fontSize = 12.sp, color = AppColors.textTertiary)
            }
            DayProfilePicker(data.points, relief, profileIndex, onProfile)
            Row {
                Text(Format.altitude(day.minAltitude), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
                Spacer(Modifier.weight(1f))
                Text("tiefster Punkt", fontSize = 12.sp, color = AppColors.textTertiary)
            }
            altitudeSourceNote(data.altitudeSpans)?.let { Banner(it, AppColors.textSecondary, Icons.Filled.Info) }
        }
    }
    Text("${day.pointCount} GPS-Punkte", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textTertiary)
}

/** Höhenverlauf des Tages nach Uhrzeit. Kurz antippen oder halten und ziehen wählt eine Stelle; sie bleibt stehen, Tempo,
 *  Höhe und Uhrzeit stehen darüber, auf der Karte steht das Tempo an der Markierung (wie iOS 4.6). Sprünge sind
 *  eingezeichnet; ein Sprung in der Nähe des Fingers (1 % der Breite) zieht die Auswahl an. */
@Composable
private fun DayProfilePicker(points: List<TrackPoint>, relief: List<DayRelief.Sample>, selection: Int?, onSelect: (Int?) -> Unit) {
    val first = points.first().timestamp
    val total = maxOf(1.0, points.last().timestamp - first)
    val jumps = remember(points) { points.indices.filter { (points[it].motion?.airtime ?: 0.0) > 0 } }
    fun pick(share: Double): Int {
        val t = first + share.coerceIn(0.0, 1.0) * total
        jumps.minByOrNull { abs(points[it].timestamp - t) }?.takeIf { abs(points[it].timestamp - t) <= 0.01 * total }?.let { return it }
        var a = 0; var b = points.size - 1
        while (a < b) { val m = (a + b) / 2; if (points[m].timestamp < t) a = m + 1 else b = m }
        return if (a > 0 && abs(points[a - 1].timestamp - t) < abs(points[a].timestamp - t)) a - 1 else a
    }
    val chosen = selection?.let { points.getOrNull(it) }
    Text(
        chosen?.let { "${Format.speed(it.speed)} · ${Format.altitude(it.altitude)} · ${Format.time(it.timestamp)}" } ?: "Antippen zeigt Tempo und Höhe",
        fontSize = 13.sp, fontWeight = if (chosen != null) FontWeight.Bold else FontWeight.Normal,
        color = if (chosen != null) AppColors.textPrimary else AppColors.textTertiary,
    )
    Box(
        Modifier.fillMaxWidth().height(140.dp)
            .pointerInput(points) { detectTapGestures { onSelect(pick((it.x / size.width).toDouble())) } }
            .pointerInput(points) { detectHorizontalDragGestures { change, _ -> onSelect(pick((change.position.x / size.width).toDouble())) } },
    ) {
        DayReliefView(relief, Modifier.fillMaxSize(), lineWidth = 2.dp, filled = false)
        val lo = relief.minOf { it.altitude }
        val range = maxOf(relief.maxOf { it.altitude } - lo, 50.0)
        Canvas(Modifier.fillMaxSize()) {
            val lw = 2.dp.toPx()
            fun pt(p: TrackPoint) = Offset(((p.timestamp - first) / total * size.width).toFloat(), (lw + (1 - (p.altitude - lo) / range) * (size.height - lw * 2)).toFloat())
            for (j in jumps) {
                drawCircle(AppColors.marker, 3.5.dp.toPx(), pt(points[j]))
                drawCircle(AppColors.ink, 3.5.dp.toPx(), pt(points[j]), style = Stroke(1.dp.toPx()))
            }
            chosen?.let {
                val q = pt(it)
                drawLine(AppColors.textSecondary, Offset(q.x, 0f), Offset(q.x, size.height), strokeWidth = 1.dp.toPx())
                drawCircle(AppColors.run, 5.dp.toPx(), q)
                drawCircle(Color.White, 5.dp.toPx(), q, style = Stroke(2.dp.toPx()))
            }
        }
    }
}

/** Hinweis, wenn die Höhe zeitweise aus dem GPS kam (wie `AltitudeSourceNote`). */
fun altitudeSourceNote(spans: List<VerticalReanalysis.Span>): String? {
    if (spans.isEmpty()) return null
    if (spans.all { it.noBarometer }) return "Höhe aus GPS: Barometer fehlt oder reagiert nicht."
    val times = spans.take(3).joinToString(", ") { "${Format.time(it.start)}–${Format.time(it.end)}" } + if (spans.size > 3) " …" else ""
    val k = spans.firstNotNullOfOrNull { it.slope }
    return if (k != null) "Höhe aus GPS ($times), Barometer reagierte nicht (k = ${Format.decimal(if (abs(k) < 0.05) 0.0 else k, 1)})."
    else "Höhe aus GPS ($times), Barometer reagierte nicht."
}

// MARK: Schwebende Abfahrt

@Composable
private fun RunFloatCard(
    number: Int, count: Int, run: Segment, points: List<TrackPoint>, resort: Resort?,
    onStep: (Int) -> Unit, onOpen: () -> Unit, onClose: () -> Unit,
) {
    val piste = run.primaryKey?.let { resort?.pisteForGroup(it) }
    var dx by remember { mutableFloatStateOf(0f) }
    AppCard(
        Modifier.pointerInput(number) {
            detectHorizontalDragGestures(onDragEnd = {
                if (dx < -50 * density) onStep(1) else if (dx > 50 * density) onStep(-1)
                dx = 0f
            }) { _, d -> dx += d }
        },
        padding = Spacing.m,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Text("Abfahrt $number", fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
            Text(Format.time(run.start), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
            Spacer(Modifier.weight(1f))
            piste?.let {
                Row(
                    Modifier.background(AppColors.field, CircleShape).padding(horizontal = Spacing.s, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    PisteDot(it.difficulty.color, 9.dp)
                    Text(it.title, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                }
            }
            RoundIconButton(Icons.Filled.Close, "Schließen", onClose, size = 30.dp)
        }
        RunProfileSparkline(points, run.startIndex..minOf(run.endIndex, points.size - 1))
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Mini("Bergab", Format.altitude(run.descent), Modifier.weight(1f))
            Mini("Zeit", Format.duration(run.duration), Modifier.weight(1f))
            Mini("Spitze", Format.speed(run.maxSpeed), Modifier.weight(1f))
            Mini("Strecke", Format.distance(run.distance), Modifier.weight(1f))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.then(if (number == 1) Modifier.padding(0.dp) else Modifier)) {
                if (number > 1) RoundIconButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "Vorige Abfahrt", { onStep(-1) }, size = 32.dp)
                else Spacer(Modifier.size(32.dp))
            }
            Spacer(Modifier.weight(1f))
            Row(
                Modifier.pressable(onOpen).background(AppColors.marker, CircleShape).border(1.5.dp, AppColors.outline, CircleShape).padding(horizontal = Spacing.m, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text("Analyse öffnen", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
                Icon(Icons.AutoMirrored.Filled.CallMade, null, tint = AppColors.ink, modifier = Modifier.size(12.dp))
            }
            Spacer(Modifier.weight(1f))
            if (number < count) RoundIconButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, "Nächste Abfahrt", { onStep(1) }, size = 32.dp)
            else Spacer(Modifier.size(32.dp))
        }
    }
}

@Composable
private fun Mini(title: String, value: String, modifier: Modifier) {
    Column(modifier.background(AppColors.gradient(AppColors.field), RoundedCornerShape(Radius.s)).padding(Spacing.s)) {
        Text(title, fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary, maxLines = 1)
        BigNumber(formatted = value, style = AppText.metricSmall)
    }
}

/** Höhenprofil einer Abfahrt als kleine Fläche: oben Kobalt, nach unten heller. */
@Composable
private fun RunProfileSparkline(points: List<TrackPoint>, range: IntRange) {
    if (range.count() < 2 || range.last >= points.size) return
    Column {
        Canvas(Modifier.fillMaxWidth().height(44.dp)) {
            val step = maxOf(1, range.count() / 120)
            val slice = (range step step).map { points[it].altitude }
            if (slice.size < 2) return@Canvas
            val lo = slice.min()
            val span = maxOf(slice.max() - lo, 20.0)
            fun pt(i: Int) = Offset(size.width * i / (slice.size - 1), (3 + (1 - (slice[i] - lo) / span) * (size.height - 6)).toFloat())
            val line = Path().apply { pt(0).let { moveTo(it.x, it.y) }; for (i in 1 until slice.size) pt(i).let { lineTo(it.x, it.y) } }
            val area = Path().apply { addPath(line); lineTo(size.width, size.height); lineTo(0f, size.height); close() }
            drawPath(area, Brush.verticalGradient(listOf(AppColors.cobalt.copy(alpha = 0.45f), AppColors.cobalt.copy(alpha = 0.05f))))
            drawPath(line, AppColors.ink, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
        Row {
            Text(Format.altitude(points[range.first].altitude), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text(Format.altitude(points[range.last].altitude), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
        }
    }
}

// MARK: Abfahrten

private enum class ListGroup { RUNS, LIFTS, PISTES }

@Composable
private fun RunsCards(data: DayData, summary: DaySummary, resort: Resort?, onOpen: (Int) -> Unit) {
    val options = buildList {
        if (summary.runs.isNotEmpty()) add(ListGroup.RUNS to "Abfahrten")
        if (summary.lifts.isNotEmpty()) add(ListGroup.LIFTS to "Lifte")
        if (resort != null && summary.pisteCounts.isNotEmpty()) add(ListGroup.PISTES to "Pisten")
    }
    var group by rememberSaveable { mutableStateOf(ListGroup.RUNS) }
    if (options.isNotEmpty()) GroupPicker(group, options, { group = it })
    when (group) {
        ListGroup.RUNS -> summary.runs.forEachIndexed { i, run -> SegmentCard(i + 1, run, null, resort) { onOpen(data.segments.indexOf(run)) } }
        ListGroup.LIFTS -> summary.lifts.forEachIndexed { i, lift ->
            SegmentCard(i + 1, lift, DaySummary.waitBefore(lift, data.segments), resort) { onOpen(data.segments.indexOf(lift)) }
        }
        ListGroup.PISTES -> if (resort != null) {
            AppCard(padding = Spacing.m) {
                for ((key, count) in summary.pisteCounts.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })) {
                    CountRow(resort.titleForGroup(key), resort.pisteForGroup(key)?.difficulty?.color ?: AppColors.textTertiary, count)
                }
            }
        }
    }
    if (summary.runs.isEmpty() && summary.lifts.isEmpty()) Text("An diesem Tag gibt es keine Fahrten.", fontSize = 13.sp, color = AppColors.textSecondary)
}

@Composable
private fun CountRow(title: String, color: Color, count: Int, onClick: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().then(if (onClick != null) Modifier.pressable(onClick) else Modifier).padding(vertical = Spacing.s),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        PisteDot(color, 12.dp)
        Text(title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
        Text("$count×", fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
    }
}

/** Eine Abfahrt oder Liftfahrt als Karte: Nummer im Sticker, Piste, Werte. */
@Composable
private fun SegmentCard(number: Int, segment: Segment, wait: Double?, resort: Resort?, onClick: () -> Unit) {
    val isRun = segment.kind == SegmentKind.RUN
    val piste = if (isRun) segment.primaryKey?.let { resort?.pisteForGroup(it) } else null
    val title = segment.primaryKey?.let { resort?.titleForGroup(it) } ?: "${segment.kind.title} $number"
    AppCard(padding = Spacing.m, radius = Radius.m, onClick = onClick) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Box(
                Modifier.size(40.dp).background(if (isRun) piste?.difficulty?.color?.copy(alpha = 0.9f) ?: AppColors.cobalt else AppColors.ink, RoundedCornerShape(12.dp))
                    .border(1.5.dp, AppColors.outline, RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center,
            ) { Text("$number", fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = if (isRun) Color.White else AppColors.marker) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row {
                    Text(title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                    Text(Format.time(segment.start), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    val style = Modifier
                    Text(Format.duration(segment.duration), style, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
                    if (isRun) {
                        Text("↓ ${Format.altitude(segment.descent)}", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
                        Text(Format.speed(segment.maxSpeed), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
                    } else {
                        Text("${if (segment.isDownhillRide) "↓" else "↑"} ${Format.altitude(segment.rideElevation)}", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
                        wait?.let { Text("⏳ ${Format.duration(it)}", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary) }
                    }
                }
            }
            Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
        }
    }
}

// MARK: Schwünge

private class TurnRow(val index: Int, val turns: Int, val lean: Double? = null, val g: Double? = null, val style: String? = null)

@Composable
private fun TurnsPage(points: List<TrackPoint>, runs: List<Segment>, onSelect: (Int) -> Unit) {
    val rows by produceState(emptyList<TurnRow>(), points, runs) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) {
            runs.mapIndexedNotNull { i, run ->
                if (run.endIndex >= points.size) return@mapIndexedNotNull null
                val slice = points.subList(run.startIndex, run.endIndex + 1)
                val tech = MotionTechnique.analyze(slice, run.startIndex)
                if (tech != null && tech.turns > 0) return@mapIndexedNotNull TurnRow(i, tech.turns, tech.maxLean, tech.maxG)
                TurnAnalysis.analyze(slice)?.let { TurnRow(i, it.turns, style = it.style.title) }
            }
        }
    }
    if (rows.isEmpty()) {
        Text("Keine Schwünge erkannt.", fontSize = 13.sp, color = AppColors.textSecondary)
        return
    }
    val deepest = rows.mapNotNull { it.lean }.maxOrNull()
    val hardest = rows.mapNotNull { it.g }.maxOrNull()
    TileGrid(
        3,
        listOf(
            { m -> StatTile("Schwünge", "${rows.sumOf { it.turns }}", m, icon = Icons.Filled.Gesture, chart = MiniChart.Bars(rows.map { it.turns.toDouble() })) },
            { m -> StatTile("Tiefste Lage", deepest?.let { "${it.roundToInt()}°" } ?: "–", m, icon = Icons.Filled.Architecture) },
            { m -> StatTile("Härtester", hardest?.let { Format.decimal(it, 2) + " G" } ?: "–", m, icon = Icons.Filled.Bolt) },
        ),
    )
    deepest?.let { SketchNote("${it.roundToInt()}° – tief gelegen!") }
    for (row in rows) {
        AppCard(padding = Spacing.m, radius = Radius.m, onClick = { onSelect(row.index) }) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Text("${row.index + 1}", Modifier.width(30.dp), fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("${row.turns} Schwünge", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                    row.style?.let { Text(it, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary) }
                    row.lean?.let { lean ->
                        BoxWithConstraints(Modifier.fillMaxWidth().height(8.dp).background(AppColors.field, CircleShape)) {
                            Box(Modifier.width(maxWidth * (minOf(lean, 60.0) / 60).toFloat()).fillMaxHeight().background(AppColors.cobalt, CircleShape))
                        }
                    }
                }
                Column(horizontalAlignment = Alignment.End) {
                    row.lean?.let { Text("${it.roundToInt()}°", fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary) }
                    row.g?.let { Text(Format.decimal(it, 2) + " G", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary) }
                }
            }
        }
    }
}

// MARK: Sprünge

/** Die längsten Sprünge des Tages. Antippen öffnet die Abfahrt, dort stehen alle. */
@Composable
private fun DayJumpsCard(jumps: DayJumps, onOpen: (Int) -> Unit) = AppCard {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Sprünge", Modifier.weight(1f), style = AppText.headline, color = AppColors.textPrimary)
        Text("${jumps.entries.size} · ${Format.decimal(jumps.totalAirtime, 1)} s in der Luft", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
    }
    for (entry in jumps.longest(3)) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 52.dp).pressable { onOpen(entry.run) },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            Box(Modifier.size(12.dp).background(AppColors.marker, CircleShape).border(1.5.dp, AppColors.outline, CircleShape))
            Column(Modifier.weight(1f)) {
                Text("${Format.decimal(entry.jump.airtime, 1)} s in der Luft", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text("Abfahrt ${entry.run + 1} · ${Format.distance(entry.jump.distance)} weit", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
            Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
        }
    }
}

@Composable
private fun JumpsPage(points: List<TrackPoint>, runs: List<Segment>, onSelect: (Int) -> Unit) {
    val perRun by produceState(emptyList<Pair<Int, List<MotionTechnique.Jump>>>(), points, runs) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) {
            runs.mapIndexedNotNull { i, run ->
                if (run.endIndex >= points.size) null
                else MotionTechnique.analyze(run, points)?.let { i to it.jumps }
            }
        }
    }
    val all = perRun.flatMap { (r, jumps) -> jumps.map { r to it } }
    if (all.isEmpty()) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Doodle(DoodleKind.SKIS, 110.dp, blob = AppColors.cobaltSoft)
            Text("Heute keine Sprünge erkannt. Sprünge misst die App mit den Bewegungssensoren.", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        return
    }
    val best = all.maxBy { it.second.airtime }
    AppCard(fill = AppColors.cobaltSoft) {
        Text("Wie hoch war das?", style = AppText.title, color = AppColors.ink)
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            JumpFigure("Airtime", Format.decimal(best.second.airtime, 1), "s", Modifier.weight(1f))
            JumpFigure("Höhe", Format.decimal(best.second.height, 1), "m", Modifier.weight(1f))
            JumpFigure("Landung", best.second.landingG?.let { Format.decimal(it, 1) } ?: "–", "G", Modifier.weight(1f))
        }
        Text("Bester Sprung in Abfahrt ${best.first + 1}", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
    }
    AppCard {
        Text("Sprünge je Abfahrt", style = AppText.eyebrow, color = AppColors.textPrimary)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            for ((r, jumps) in perRun) {
                Column(Modifier.weight(1f).pressable { onSelect(r) }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    repeat(jumps.size) { Box(Modifier.size(9.dp).background(AppColors.cobalt, CircleShape)) }
                    Text("${r + 1}", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
                }
            }
        }
    }
    all.forEachIndexed { k, (r, jump) ->
        AppCard(padding = Spacing.m, radius = Radius.m, onClick = { onSelect(r) }) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Box(Modifier.size(32.dp).background(AppColors.marker, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.ArrowOutward, null, tint = AppColors.ink, modifier = Modifier.size(16.dp))
                }
                Text("Sprung ${k + 1} · Abfahrt ${r + 1}", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text("${Format.decimal(jump.airtime, 1)} s", fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
            }
        }
    }
}

@Composable
private fun JumpFigure(title: String, value: String, unit: String, modifier: Modifier) {
    AppCard(modifier, padding = Spacing.s, radius = Radius.m) {
        Text(title, style = AppText.eyebrow, color = AppColors.textSecondary)
        BigNumber(value, unit, AppText.metric)
    }
}

// MARK: Gebiet

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AreaPage(summary: DaySummary, resort: Resort?, onSelect: (String) -> Unit) {
    if (resort == null) {
        Text("Für diesen Tag gibt es keine Skigebiets-Daten.", fontSize = 13.sp, color = AppColors.textSecondary)
        return
    }
    val pistes = summary.pisteCounts.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
    val lifts = summary.liftCounts.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
    TileGrid(
        2,
        listOf(
            { m -> StatTile("Pisten", "${pistes.size}", m, icon = Icons.Filled.Flag, chart = MiniChart.Bars(pistes.map { it.value.toDouble() })) },
            { m -> StatTile("Lifte", "${lifts.size}", m, icon = Icons.Filled.Workspaces, tint = AppColors.lift, chart = MiniChart.Bars(lifts.map { it.value.toDouble() })) },
        ),
    )
    SectionTitle("Pisten des Tages")
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val columns = maxOf(1, ((maxWidth + Spacing.s) / (58.dp + Spacing.s)).toInt())
        val cell = (maxWidth - Spacing.s * (columns - 1)) / columns
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            for ((key, count) in pistes) {
                val piste = resort.pisteForGroup(key)
                val shape = RoundedCornerShape(Radius.s)
                val onFill = AppColors.onFill(piste?.difficulty?.color ?: AppColors.cobalt)
                Column(
                    Modifier.width(cell).height(52.dp).pressable { onSelect(key) }.background(piste?.difficulty?.color ?: AppColors.cobalt, shape).border(1.5.dp, AppColors.outline, shape),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    Text(piste?.ref ?: resort.titleForGroup(key), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = onFill, maxLines = 1)
                    Text("$count×", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = onFill)
                }
            }
        }
    }
    SectionTitle("Lifte des Tages")
    AppCard(padding = Spacing.m) {
        lifts.forEachIndexed { i, (key, count) ->
            CountRow(resort.titleForGroup(key), AppColors.lift, count) { onSelect(key) }
            if (i < lifts.lastIndex) HorizontalDivider(color = AppColors.stroke)
        }
    }
}
