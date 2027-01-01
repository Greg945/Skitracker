package com.greg.skitracker.features.mountain

import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.text.style.TextAlign
import com.greg.skitracker.core.routing.entry
import android.graphics.BitmapFactory
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.filled.CallMade
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.Hexagon
import androidx.compose.material.icons.filled.HourglassBottom
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.School
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.filled.Watch
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SportsScore
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Wc
import androidx.compose.material.icons.filled.Workspaces
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppRouter
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.MountainPage
import com.greg.skitracker.app.Screen
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.LevelProgress
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.analysis.levels
import com.greg.skitracker.core.analysis.nearestUndriven
import com.greg.skitracker.core.analysis.nextMilestone
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.PlanProjection
import com.greg.skitracker.core.map.MapOverlays
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.routing.GoalSearch
import com.greg.skitracker.core.routing.NavigationOrigin
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.core.routing.RouteTimetable
import com.greg.skitracker.core.routing.SkiNetwork
import com.greg.skitracker.core.routing.SkiRoute
import com.greg.skitracker.core.routing.StationEnd
import com.greg.skitracker.core.routing.station
import com.greg.skitracker.core.routing.topOfPiste
import com.greg.skitracker.core.status.ResortStatus
import com.greg.skitracker.core.store.SeasonTotals
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.designsystem.AlpineScene
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.ColorBarItem
import com.greg.skitracker.designsystem.ColorBars
import com.greg.skitracker.designsystem.Doodle
import com.greg.skitracker.designsystem.DoodleEmptyState
import com.greg.skitracker.designsystem.DoodleKind
import com.greg.skitracker.designsystem.Dot
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PercentRing
import com.greg.skitracker.designsystem.PisteDot
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ProgressRing
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.TabHeader
import com.greg.skitracker.designsystem.TabOption
import com.greg.skitracker.designsystem.TileGrid
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.rememberPageScroll
import com.greg.skitracker.features.crew.rememberFriendPins
import com.greg.skitracker.features.history.rememberSeasonTotals
import com.greg.skitracker.features.map.ResortMap
import com.greg.skitracker.features.map.SunButton
import com.greg.skitracker.features.map.SunChip
import com.greg.skitracker.features.map.SunTimePanel
import com.greg.skitracker.features.map.SunUpdates
import com.greg.skitracker.features.map.MeCone
import com.greg.skitracker.features.map.rememberMyLocation
import com.greg.skitracker.features.map.rememberSunOverlay
import com.greg.skitracker.features.profile.RiderAvatar
import com.greg.skitracker.infrastructure.HeadingSensor
import com.greg.skitracker.features.ratings.RatingText
import com.greg.skitracker.features.weather.WeatherCard
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Berg (wie `MountainView.swift`): das Skigebiet und was du dort schon kennst, in fünf Unter-Tabs. Übersicht
 * (Landschaft mit Wetter, Fortschritt, Pistenplan), Pisten (Fortschritt, nächste offene Piste), Navi (Route zu
 * Lift oder Piste), Lifte (Wartezeiten, deine Lifte) und Plan (Pistenplan mit Standort).
 */
/** Mit den Pisten des laufenden Skitags, sonst gälten sie bis zum Beenden als „noch nicht gefahren“ (wie iOS 4.39). */
@Composable
internal fun withToday(totals: SeasonTotals?): SeasonTotals? {
    val c = LocalContext.current.container
    val live by c.tracking.live.collectAsState()
    var today by remember { mutableStateOf<Map<Double, com.greg.skitracker.core.tracking.DayAnalyzer.FinishedRun>>(emptyMap()) }
    val finishedEnd = live.segments.dropLast(1).lastOrNull { it.kind == com.greg.skitracker.core.domain.SegmentKind.RUN }?.end
    val skiing = live.isRecording && live.mode == com.greg.skitracker.core.tracking.TrackingMode.SKI
    LaunchedEffect(finishedEnd, skiing) {
        val resort = c.defaultResort
        if (!skiing || resort == null) { today = emptyMap(); return@LaunchedEffect }
        val matches = c.tracking.matchFinishedRuns(today, resort)
        // Verschiebt sich der Beginn einer Abfahrt nachträglich, soll die alte Fassung nicht doppelt zählen.
        val starts = c.tracking.live.value.segments.filter { it.kind == com.greg.skitracker.core.domain.SegmentKind.RUN }.map { it.start }.toSet()
        today = matches.filterKeys { it in starts }
    }
    if (totals == null || today.isEmpty()) return totals
    val counts = mutableMapOf<String, Int>()
    for (run in today.values) for (key in run.matches.mapNotNull { it.key }.toSet()) counts[key] = (counts[key] ?: 0) + 1
    return totals.addingToday(counts)
}

@Composable
fun MountainScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val router = c.router
    val resort = c.defaultResort
    val totals = withToday(rememberSeasonTotals())
    Column(Modifier.fillMaxSize()) {
        if (resort == null) {
            PageScroll { DoodleEmptyState(DoodleKind.PEAK_FLAG, "Keine Kartendaten", "Das Skigebiets-Paket fehlt.") }
            return@Column
        }
        TabHeader(
            "Berg", router.mountainPage,
            listOf(
                TabOption(MountainPage.OVERVIEW, "Übersicht", Icons.Filled.Landscape),
                TabOption(MountainPage.PISTES, "Pisten & Lifte", Icons.Filled.SportsScore),
                TabOption(MountainPage.NAVIGATE, "Navi", Icons.Filled.Navigation),
            ),
            { router.mountainPage = it }, subtitle = resort.manifest.name,
        ) { RoundIconButton(Icons.Filled.Settings, "Einstellungen", { nav.push(Screen.Settings) }, size = 40.dp) }
        when (router.mountainPage) {
            MountainPage.OVERVIEW -> OverviewPage(resort, totals)
            MountainPage.PISTES -> {
                GroupPicker(router.showsLifts, listOf(false to "Pisten", true to "Lifte"), { router.showsLifts = it },
                    Modifier.padding(horizontal = Spacing.l, vertical = Spacing.xs))
                if (router.showsLifts) LiftsPage(resort, totals) else PistesPage(resort, totals)
            }
            MountainPage.NAVIGATE -> NavigatePage(resort, totals?.collection?.items.orEmpty().filter { !it.driven }.map { it.key }.toSet())
        }
    }
}

// MARK: Übersicht

@Composable
private fun OverviewPage(resort: Resort, totals: SeasonTotals?) {
    val c = LocalContext.current.container
    val nav = navigator
    val weather by c.weather.weather.collectAsState()
    val pins = rememberFriendPins(onMountain = true)
    LaunchedEffect(Unit) { c.weather.refresh() }
    DisposableEffect(Unit) {
        c.crew.startLive()
        onDispose { c.crew.stopLive() }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberPageScroll())) {
        Box(Modifier.fillMaxWidth().height(300.dp)) {
            AlpineScene(Modifier.fillMaxSize(), showRun = true, peaksTrailing = true)
            Column(Modifier.padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                val pistes = resort.pistes.filter { !it.isArea }.map { it.groupKey }.toSet().size
                val lifts = resort.lifts.map { it.groupKey }.toSet().size
                StickerChip("$pistes Pisten · $lifts Lifte · offline", Icons.Filled.AcUnit, Color.White)
                weather?.let { w ->
                    StickerChip("${w.valley.current.temperature.roundToInt()}° im Tal", Icons.Filled.Thermostat, Color.White)
                    StickerChip("${w.summit.current.temperature.roundToInt()}° am Berg", Icons.Filled.Thermostat, AppColors.marker)
                }
            }
        }
        Column(
            Modifier.padding(horizontal = Spacing.l).offset(y = -Spacing.xxl).padding(bottom = Spacing.l),
            verticalArrangement = Arrangement.spacedBy(Spacing.l),
        ) {
            ResortStatusCard(resort)
            WayHomeRow()
            AvalancheRow()
            val webcams = remember(resort.id) { c.assets.webcams(resort.id)?.webcams.orEmpty().size }
            if (webcams > 0) AppCard(padding = Spacing.m) {
                LinkRow("Webcams", "$webcams Kameras: wie es oben gerade aussieht", Icons.Filled.PhotoCamera) { nav.push(Screen.Webcams) }
            }
            if (c.restaurants.isNotEmpty()) AppCard(padding = Spacing.m) {
                LinkRow("Restaurants", "Speisekarten, Zeiten und wo Après-Ski ist", Icons.Filled.Restaurant) { nav.push(Screen.Restaurants) }
            }
            AppCard(padding = Spacing.m) {
                LinkRow("Snowboard lernen", "Für den ersten Tag: Übungen mit Animation", Icons.Filled.School) { nav.push(Screen.LearnSnowboard) }
            }
            AppCard(padding = Spacing.m) {
                LinkRow("KI-Technikanalyse", "Filmen und Tipps zu deiner Technik bekommen", Icons.Filled.Videocam) { nav.push(Screen.Coach) }
            }
            AppCard(padding = Spacing.m) {
                val source by c.settings.source.collectAsState()
                val detail = if (source.bandTest) "Sensor am Bein ist an" else if (source.bandDisplay) "Anzeige am Handgelenk ist an" else "Als Anzeige am Handgelenk oder Sensor am Bein"
                LinkRow("Huawei Band", detail, Icons.Filled.Watch) { nav.push(Screen.Band) }
            }
            totals?.let { ProgressTiles(it) }
            pins.firstOrNull()?.let { pin ->
                AppCard(padding = Spacing.m, onClick = { c.router.tab = AppTab.Today }) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        RiderAvatar(pin.id, pin.initial, pin.color, 40.dp)
                        Column(Modifier.weight(1f)) {
                            Text("${pin.name} ist gerade am Berg", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                            Text(pin.detail, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
                        }
                        Icon(Icons.Filled.Map, null, tint = AppColors.ink, modifier = Modifier.size(18.dp))
                    }
                }
            }
            PlanCard(resort.id) { c.router.mapMode = AppRouter.MapMode.PLAN; c.router.tab = AppTab.Today }
            WeatherCard()
            Text(resort.manifest.attribution, fontSize = 11.sp, color = AppColors.textTertiary)
        }
    }
}

@Composable
private fun ProgressTiles(t: SeasonTotals) {
    val c = LocalContext.current.container
    val nav = navigator
    Row(Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Max), horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        t.collection?.let { col ->
            AppCard(Modifier.weight(1f).fillMaxHeight(), onClick = { c.router.mountainPage = MountainPage.PISTES; c.router.showsLifts = false }) {
                PercentRing(col.progress, 64.dp, 8.dp)
                Text("Pisten", style = AppText.eyebrow, color = AppColors.textSecondary)
                Text("${col.drivenCount} von ${col.items.size}", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            }
        }
        if (t.waits.liftRides > 0) {
            AppCard(Modifier.weight(1f).fillMaxHeight(), fill = AppColors.markerSoft, onClick = { nav.push(Screen.WaitTimes) }) {
                Box(Modifier.height(64.dp), contentAlignment = Alignment.BottomStart) { BigNumber(formatted = Format.hoursMinutes(t.waits.total), style = AppText.metric) }
                Text("Wartezeit", style = AppText.eyebrow, color = AppColors.textSecondary)
                Text("an ${t.waits.liftRides} Liftfahrten", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            }
        }
    }
}

/** Vorschau des Pistenplans; führt zum zoombaren Plan mit Standort. */
@Composable
private fun PlanCard(resortID: String, onClick: () -> Unit) {
    val c = LocalContext.current.container
    val thumb by produceState<ImageBitmap?>(null, resortID) {
        value = withContext(Dispatchers.IO) {
            val file = c.assets.pistePlanImage(resortID) ?: return@withContext null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            val opts = BitmapFactory.Options().apply { inSampleSize = maxOf(1, bounds.outWidth / 900) }
            BitmapFactory.decodeFile(file.absolutePath, opts)?.asImageBitmap()
        }
    }
    AppCard(padding = Spacing.s, onClick = onClick) {
        Box(Modifier.fillMaxWidth().height(176.dp).clip(RoundedCornerShape(Radius.l - Spacing.s)).background(AppColors.field)) {
            thumb?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
        }
        Row(Modifier.padding(horizontal = Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
                Text("Pistenplan", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text("Zoombar, mit deinem Standort", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
            Box(Modifier.size(40.dp).background(AppColors.ink, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.AutoMirrored.Filled.CallMade, null, tint = AppColors.marker, modifier = Modifier.size(18.dp))
            }
        }
    }
}

// MARK: Pisten

internal val PisteCollection.Level.title: String
    get() = when (this) {
        PisteCollection.Level.BLUE -> "Blau"
        PisteCollection.Level.RED -> "Rot"
        PisteCollection.Level.BLACK -> "Schwarz"
        PisteCollection.Level.ROUTE -> "Skirouten"
    }

private val PisteCollection.Level.color: Color
    get() = when (this) {
        PisteCollection.Level.BLUE -> AppColors.pisteBlue
        PisteCollection.Level.RED -> AppColors.pisteRed
        PisteCollection.Level.BLACK -> AppColors.pisteBlack
        PisteCollection.Level.ROUTE -> AppColors.pisteOrange
    }

/** Ausweichstart, wenn du nicht im Skigebiet bist: Bergstation der Silvrettabahn (Idalp) bzw. Mitte. */
private fun fallbackStart(resort: Resort): GeoPoint =
    resort.lifts.firstOrNull { it.groupKey == "lift:A1" }?.line?.lastOrNull() ?: resort.lifts.firstOrNull()?.line?.lastOrNull()
        ?: GeoPoint(resort.manifest.center[1], resort.manifest.center[0])

@Composable
private fun PistesPage(resort: Resort, totals: SeasonTotals?) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val me = rememberMyLocation(context)
    val router = c.router
    val level = router.pisteLevel
    val col = totals?.collection
    // Solange nur der Ladekreis da ist, eine eigene Stelle: Die kurze Seite würde die gemerkte auf 0 kürzen.
    PageScroll(state = if (col == null) rememberScrollState() else router.pistesScroll) {
        if (col == null) {
            Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            return@PageScroll
        }
        AppCard {
            Row(verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
                    Text(resort.manifest.name, style = AppText.title, color = AppColors.textPrimary, maxLines = 2)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(Icons.Filled.Place, null, tint = AppColors.textSecondary, modifier = Modifier.size(14.dp))
                        Text("Österreich · Schweiz", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                    }
                }
                PercentRing(col.progress, 88.dp, 11.dp)
            }
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                Text("${col.drivenCount}", fontSize = 28.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                Text("von ${col.items.size} Pisten", Modifier.padding(bottom = 4.dp), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
                Spacer(Modifier.weight(1f))
                col.nextMilestone?.let {
                    Text(
                        "noch ${it.missing} bis ${(it.target * 100).toInt()} %",
                        Modifier.padding(bottom = 4.dp).background(AppColors.marker, CircleShape).padding(horizontal = Spacing.s, vertical = 4.dp),
                        fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.ink,
                    )
                }
            }
            ColorBars(col.levels.map { ColorBarItem(it.level.name, it.done, it.total, it.level.color) })
        }
        val here = me?.takeIf { resort.manifest.contains(it) } ?: fallbackStart(resort)
        // Schnellste noch fehlende Piste nach Fahrzeit, nicht nach Luftlinie (iOS 4.24). Neu bei rund 200 m, anderem Können oder Stand.
        val navState by c.navigation.state.collectAsState()
        val closedNow = c.navigation.closedGroups()
        val nextKey = listOf(Math.round(here.latitude * 500), Math.round(here.longitude * 350), navState.ability, closedNow, col.drivenCount)
        // Mit dem letzten Vorschlag beginnen, sonst fehlt die Karte beim Zurückkommen kurz und die Liste rutscht.
        LaunchedEffect(nextKey) {
            val missing = col.items.filter { !it.driven }
            val tour = c.navigation.planTour(missing.map { it.key }.toSet(), here, resort, 6 * 3600.0, maxCount = 1)
            router.nextPiste = tour?.let { t -> missing.firstOrNull { it.key == t.keys.firstOrNull() }?.let { it to t.timeToFirst } }
        }
        router.nextPiste?.takeIf { next -> col.items.any { it.key == next.first.key && !it.driven } }?.let { (item, time) ->
            Box {
                AppCard(fill = AppColors.violet) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                        Icon(Icons.Filled.Flag, null, tint = Color.White, modifier = Modifier.size(14.dp))
                        Text("Schnellste neue Piste", style = AppText.eyebrow, color = Color.White)
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        PisteDot(item.difficulty.color, 18.dp)
                        Column {
                            Text(item.title, fontSize = 20.sp, fontWeight = FontWeight.ExtraBold, color = Color.White)
                            Text("in etwa ${maxOf(1, Math.round(time / 60).toInt())} min dort, ohne Anstehen", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                        PrimaryButton("Hinführen", Modifier.weight(1f), Icons.Filled.Navigation, fill = AppColors.marker) {
                            c.router.pendingGoal = NavigationService.Goal.Group(item.key)
                            c.router.mountainPage = MountainPage.NAVIGATE
                        }
                        SecondaryButton("Details", Modifier.weight(1f), Icons.Filled.Info) { nav.push(Screen.Element(item.key)) }
                    }
                    Text("Runde über mehrere neue Pisten", Modifier.fillMaxWidth().pressable {
                        c.router.pendingTourHours = 2
                        c.router.mountainPage = MountainPage.NAVIGATE
                    }.padding(vertical = Spacing.s), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Color.White)
                }
                Box(Modifier.align(Alignment.TopEnd).offset(x = -Spacing.l, y = -Spacing.l)) {
                    Doodle(DoodleKind.PEAK_FLAG, 56.dp, ink = AppColors.ink, blob = AppColors.marker, tilt = 10f)
                }
            }
        }
        AppCard(padding = Spacing.m) {
            LinkRow("Fortschritt auf der Karte", "Was du gefahren bist und was noch fehlt", Icons.Filled.Map) { nav.push(Screen.CollectionMap) }
            HorizontalDivider(color = AppColors.stroke)
            LinkRow("Pisten vergleichen", "Die steilsten, die längsten und die ohne Flachstück", Icons.Filled.Straighten) { nav.push(Screen.PisteCompare) }
            HorizontalDivider(color = AppColors.stroke)
            LinkRow("Bewertungen und Tipps", "Die besten Pisten und Tipps deiner Freunde", Icons.Filled.Star) { nav.push(Screen.CrewRatings) }
        }
        SecondaryButton("Sammlung und Abzeichen", Modifier.fillMaxWidth(), Icons.Filled.Hexagon) { nav.push(Screen.PisteCollection) }
        val levels = col.levels.map { it.level }
        if (levels.isNotEmpty()) {
            val shown = if (level in levels) level else levels.first()
            GroupPicker(shown, levels.map { it to it.title }, { router.pisteLevel = it })
            Checklist(col.items(shown))
        }
    }
}

/** Zeile, die zu einer eigenen Seite führt. */
@Composable
private fun LinkRow(title: String, detail: String, icon: ImageVector, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().pressable(onClick), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Box(Modifier.size(36.dp).background(AppColors.gradient(AppColors.cobalt), CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = AppColors.onAccent, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text(detail, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Checklist(items: List<PisteCollection.Item>) {
    val nav = navigator
    val c = LocalContext.current.container
    val ratings by c.ratings.state.collectAsState()
    val status by c.resortStatus.status.collectAsState()
    val closed = status?.takeIf { it.isFresh(System.currentTimeMillis() / 1000.0) }?.closedGroups.orEmpty()
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val columns = maxOf(1, ((maxWidth + Spacing.s) / (64.dp + Spacing.s)).toInt())
        val cell = (maxWidth - Spacing.s * (columns - 1)) / columns
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            for (item in items) {
                val shape = RoundedCornerShape(Radius.s)
                val stars = ratings.book.ratings[item.key]?.stars?.takeIf { item.driven }
                val isClosed = item.key in closed
                val spoken = listOfNotNull(
                    item.title, if (item.driven) "gefahren" else "noch nicht gefahren",
                    stars?.let { RatingText.stars(it.toDouble()) }, if (isClosed) "heute geschlossen" else null,
                ).joinToString(", ")
                Column(
                    Modifier.width(cell).height(60.dp).semantics { contentDescription = spoken }.pressable { nav.push(Screen.Element(item.key)) }
                        .background(if (item.driven) item.difficulty.color else AppColors.surface, shape)
                        .border(1.5.dp, if (item.driven) AppColors.outline else AppColors.stroke, shape),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    val tint = if (item.driven) AppColors.onFill(item.difficulty.color) else AppColors.textSecondary
                    Text(item.ref, fontSize = 16.sp, fontWeight = FontWeight.ExtraBold, color = tint, maxLines = 1)
                    if (stars != null) Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("$stars", fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, color = tint)
                        Icon(Icons.Filled.Star, null, tint = tint, modifier = Modifier.size(12.dp))
                    }
                    else if (item.driven) Icon(Icons.Filled.Check, null, tint = tint, modifier = Modifier.size(14.dp))
                    else if (isClosed) Text("zu", fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, color = tint)
                    else Box(Modifier.size(12.dp).border(1.5.dp, tint, CircleShape))
                }
            }
        }
    }
}

// MARK: Navi

@Composable
private fun NavigatePage(resort: Resort, undriven: Set<String>) {
    val context = LocalContext.current
    val c = context.container
    val state by c.navigation.state.collectAsState()
    val me = rememberMyLocation(context)
    val scope = rememberCoroutineScope()
    var query by remember { mutableStateOf("") }
    var goal by remember { mutableStateOf<NavigationService.Goal?>(null) }
    var route by remember { mutableStateOf<SkiRoute?>(null) }
    var planning by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var failedGoal by remember { mutableStateOf<String?>(null) }
    var failedTour by remember { mutableStateOf(false) }
    val status by c.resortStatus.status.collectAsState()
    LaunchedEffect(Unit) { c.resortStatus.refresh() }
    val isHere = me != null && resort.manifest.contains(me)
    val origin by c.navigation.origin.collectAsState()
    var pickingStart by remember { mutableStateOf(false) }
    val start = origin?.point ?: if (isHere) me!! else fallbackStart(resort)
    fun plan(new: NavigationService.Goal) {
        goal = new; planning = true; failed = false; if (new !is NavigationService.Goal.Tour) failedTour = false
        scope.launch {
            val r = c.navigation.preview(new, start, resort)
            if (goal != new) return@launch   // inzwischen anderes Ziel angetippt
            planning = false
            route = r
            failed = r == null
            if (r == null) {
                goal = null
                failedGoal = when (new) {
                    is NavigationService.Goal.Group -> resort.titleForGroup(new.key)
                    is NavigationService.Goal.Point -> new.title
                    is NavigationService.Goal.Tour -> null
                }
            }
        }
    }
    fun plan(key: String) = plan(NavigationService.Goal.Group(key))
    fun nearest(kind: ResortPlace.Kind) {
        planning = true; failed = false; goal = null
        scope.launch {
            val found = c.navigation.nearest(c.places.filter { it.kind == kind }.map { NavigationService.Place(it.point, it.title) }, start, resort)
            if (goal != null) return@launch   // inzwischen selbst ein Ziel angetippt
            planning = false
            goal = found?.first; route = found?.second; failed = found == null; failedGoal = null
        }
    }
    /** So viele neue Pisten wie möglich in 1 bis 3 Stunden (iOS 4.24). */
    fun planTour(hours: Int) {
        planning = true; failed = false; failedTour = false; goal = null
        scope.launch {
            // Von hier aus gilt der Betriebsschluss, bei einem selbst gewählten Start nicht (Planung für einen anderen Tag, iOS 4.26)
            val limits = if (origin == null && isHere) {
                c.updateWayHome(start)
                c.wayHome.tourLimits(c.resortStatus.hours, c.resortStatus.status.value)
            } else null
            val tour = c.navigation.planTour(undriven, start, resort, hours * 3600.0, limits = limits)
            if (goal != null) return@launch   // inzwischen selbst ein Ziel angetippt
            if (tour != null) plan(NavigationService.Goal.Tour(tour.keys.toList())) else { planning = false; failed = true; failedTour = true }
        }
    }
    LaunchedEffect(Unit) { c.router.pendingGoal?.let { c.router.pendingGoal = null; plan(it) } }
    LaunchedEffect(undriven.isNotEmpty()) { if (undriven.isNotEmpty()) c.router.pendingTourHours?.let { c.router.pendingTourHours = null; planTour(it) } }
    LaunchedEffect(state.ability, origin) { goal?.let { g -> if (route != null) plan(g) } }
    // Alle Ziele einmal sortiert, die Suche läuft nur über die fertige Liste.
    val known = remember(resort, c.places.size) {
        val seen = HashSet<String>()
        val out = ArrayList<Destination>()
        for (l in resort.lifts.sortedWith { a, b -> PisteCollection.naturalCompare(a.title, b.title) }) {
            if (seen.add(l.groupKey)) out += Destination(l.groupKey, resort.titleForGroup(l.groupKey), true, AppColors.lift)
        }
        for (p in resort.pistes.filter { !it.isArea && !it.ref.isNullOrEmpty() }.sortedWith { a, b -> PisteCollection.naturalCompare(a.ref ?: "", b.ref ?: "") }) {
            if (seen.add(p.groupKey)) out += Destination(p.groupKey, p.title, false, p.difficulty.color)
        }
        for (h in c.places.filter { it.kind == ResortPlace.Kind.HUT }.sortedBy { it.title }) {
            out += Destination("place:${h.id}", h.title, false, AppColors.marker, h)
        }
        out
    }
    val destinations = remember(known, query) {
        if (query.isBlank()) known.filter { it.place == null } else GoalSearch.matches(known, query) { it.title }
    }
    val recentKeys by c.navigation.recentGoals.collectAsState()
    /** Die letzten Ziele, die es hier gibt. */
    val recent = remember(known, recentKeys) { recentKeys.mapNotNull { key -> known.firstOrNull { it.key == key || it.title == key } }.take(3) }
    if (pickingStart) StartPicker(resort) { pickingStart = false }
    PageScroll(spacing = Spacing.m) {
        if (state.isActive) Banner("Navigation läuft: ${state.route?.goalTitle ?: ""}", AppColors.accentText, Icons.Filled.Navigation)
        GroupPicker(
            state.ability,
            listOf(SkiNetwork.Ability.EASY to "Nur blau", SkiNetwork.Ability.INTERMEDIATE to "Bis rot", SkiNetwork.Ability.EXPERT to "Alle"),
            { c.navigation.setAbility(it) },
        )
        Row(
            Modifier.fillMaxWidth().clickable { pickingStart = true }.padding(vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
        ) {
            Icon(if (origin == null && isHere) Icons.Filled.MyLocation else Icons.Filled.Place, null, tint = AppColors.textSecondary, modifier = Modifier.size(14.dp))
            Text(
                when {
                    origin != null -> "Start: ${origin!!.title}"
                    isHere -> "Start: dein Standort"
                    else -> "Start: Idalp (du bist gerade nicht im Skigebiet)"
                },
                Modifier.weight(1f), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary,
            )
            Text("Ändern", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.cobalt)
        }
        val o = origin
        if (o != null && isHere && GeoMath.distance(me!!, o.point) > 200) {
            Text("Unterwegs zählt dein echter Standort: Die Führung plant ab dort neu.", fontSize = 12.sp, color = AppColors.textTertiary)
        }
        val r = route
        val g = goal
        if (r != null && g != null) {
            RoutePreview(resort, r, goalKey = (g as? NavigationService.Goal.Group)?.key, startsHere = origin == null && isHere, onStart = {
                c.navigation.start(r, g, if (isHere) start else null)
                c.router.tab = AppTab.Today
            }, onClose = { route = null; goal = null })
        } else {
            Row(
                Modifier.fillMaxWidth().background(AppColors.surface, CircleShape).border(1.5.dp, AppColors.outline, CircleShape).padding(Spacing.m),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
            ) {
                Icon(Icons.Filled.Search, null, tint = AppColors.textTertiary)
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Text("Lift, Piste oder Hütte suchen", color = AppColors.textTertiary, fontSize = 16.sp)
                    BasicTextField(query, { query = it }, singleLine = true, textStyle = TextStyle(fontSize = 16.sp, color = AppColors.textPrimary), modifier = Modifier.fillMaxWidth())
                }
                if (query.isNotEmpty()) Icon(Icons.Filled.Cancel, "Suche löschen", tint = AppColors.textTertiary, modifier = Modifier.pressable { query = "" })
            }
            if (failed) Banner(if (failedTour) "In dieser Zeit geht sich keine neue Piste aus. Probier mehr Zeit oder ein anderes Können." else "Kein Weg ${failedGoal?.let { "zu „$it“ " } ?: ""}gefunden. Probier ein anderes Können.", AppColors.danger, Icons.Filled.Warning)
            if (query.isEmpty() && undriven.isNotEmpty()) AppCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    Icon(Icons.Filled.Flag, null, tint = AppColors.textPrimary, modifier = Modifier.size(16.dp))
                    Text("Runde über neue Pisten", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    for (hours in 1..3) SecondaryButton("$hours h", Modifier.weight(1f)) { if (!planning) planTour(hours) }
                }
                Text("Reine Fahrzeit, ohne Anstehen. Nur offene Pisten, passend zum Können oben, und so, dass du danach noch heimkommst.", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
            if (query.isEmpty() && recent.isNotEmpty()) {
                SectionTitle("Zuletzt")
                GoalList(recent, status, goal.takeIf { planning }) { plan(it.goal) }
            }
            if (query.isEmpty() && c.places.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    SecondaryButton("Nächste Hütte", Modifier.weight(1f), icon = Icons.Filled.Restaurant) { if (!planning) nearest(ResortPlace.Kind.HUT) }
                    SecondaryButton("Nächstes WC", Modifier.weight(1f), icon = Icons.Filled.Wc) { if (!planning) nearest(ResortPlace.Kind.TOILET) }
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Ansagen sprechen", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                androidx.compose.material3.Switch(state.speaks, { c.navigation.setSpeaks(it) })
            }
            if (destinations.isEmpty()) Text(
                "Nichts gefunden. Suche nach einer Nummer („11“, „B2“) oder einem Namen.", fontSize = 15.sp, color = AppColors.textSecondary,
            ) else GoalList(destinations, status, goal.takeIf { planning }) { plan(it.goal) }
        }
    }
}

/** Ziele untereinander in einer Tafel. [planned]: für dieses Ziel wird gerade geplant. */
@Composable
private fun GoalList(goals: List<Destination>, status: ResortStatus?, planned: NavigationService.Goal?, onPick: (Destination) -> Unit) {
    val fresh = status?.takeIf { it.isFresh(System.currentTimeMillis() / 1000.0) }
    val shape = RoundedCornerShape(Radius.m)
    Column(Modifier.fillMaxWidth().background(AppColors.surface, shape).border(1.5.dp, AppColors.stroke, shape).padding(horizontal = Spacing.m)) {
        goals.forEachIndexed { i, d ->
            if (i > 0) HorizontalDivider(color = AppColors.stroke)
            Row(
                Modifier.fillMaxWidth().heightIn(min = 52.dp).clickable { onPick(d) },
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
            ) {
                Box(Modifier.size(30.dp), contentAlignment = Alignment.Center) {
                    if (d.place != null || d.isLift) {
                        Box(Modifier.size(30.dp).background(AppColors.gradient(AppColors.cobalt), CircleShape), contentAlignment = Alignment.Center) {
                            Icon(if (d.isLift) Icons.Filled.Workspaces else Icons.Filled.Restaurant, null, tint = AppColors.onAccent, modifier = Modifier.size(16.dp))
                        }
                    } else PisteDot(d.color, 16.dp)
                }
                Text(d.title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                fresh?.state(d.key)?.takeIf { it != ResortStatus.State.OPEN }?.let {
                    Text(StatusText.title(it), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.danger)
                }
                if (planned == d.goal) CircularProgressIndicator(Modifier.size(18.dp), color = AppColors.cobalt, strokeWidth = 2.dp)
                else Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
            }
        }
    }
}

/** Startort wählen: eigener Standort, Punkt auf der Karte, Tal- oder Bergstation, oben an einer Piste oder eine Hütte (wie `StartPicker.swift`). */
@Composable
private fun StartPicker(resort: Resort, onDismiss: () -> Unit) {
    val c = LocalContext.current.container
    var query by remember { mutableStateOf("") }
    var onMap by remember { mutableStateOf(false) }
    if (onMap) {
        StartMapPicker(resort, onDismiss = { onMap = false }) { c.navigation.setOrigin(it); onDismiss() }
        return
    }
    val all = remember(resort) {
        buildList {
            for (key in resort.lifts.map { it.groupKey }.distinct().sortedWith { a, b -> PisteCollection.naturalCompare(resort.titleForGroup(a), resort.titleForGroup(b)) }) {
                val title = resort.titleForGroup(key)
                resort.station(StationEnd.BOTTOM, key)?.let { add(NavigationOrigin(it, "Talstation $title")) }
                resort.station(StationEnd.TOP, key)?.let { add(NavigationOrigin(it, "Bergstation $title")) }
            }
            for (key in resort.pistes.filter { !it.isArea && !it.ref.isNullOrEmpty() }.map { it.groupKey }.distinct()
                .sortedWith { a, b -> PisteCollection.naturalCompare(resort.titleForGroup(a), resort.titleForGroup(b)) }) {
                resort.topOfPiste(key)?.let { add(NavigationOrigin(it, "Oben an ${resort.titleForGroup(key)}")) }
            }
            for (h in c.places.filter { it.kind == ResortPlace.Kind.HUT && it.name != null }.sortedBy { it.title }) add(NavigationOrigin(h.point, h.title))
        }
    }
    val shown = if (query.isBlank()) all else all.filter { it.title.contains(query.trim(), ignoreCase = true) }
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onDismiss) { Text("Abbrechen") } },
        title = { Text("Start wählen") },
        text = {
            Column(Modifier.heightIn(max = 480.dp)) {
                OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), placeholder = { Text("Lift, Piste oder Hütte") }, singleLine = true)
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    Text("Mein Standort", Modifier.fillMaxWidth().clickable { c.navigation.setOrigin(null); onDismiss() }.padding(vertical = 10.dp),
                        fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.cobalt)
                    if (query.isBlank()) Text("Auf der Karte wählen", Modifier.fillMaxWidth().clickable { onMap = true }.padding(vertical = 10.dp),
                        fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.cobalt)
                    for (o in shown.take(150)) {
                        Text(o.title, Modifier.fillMaxWidth().clickable { c.navigation.setOrigin(o); onDismiss() }.padding(vertical = 8.dp),
                            fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary, maxLines = 1)
                    }
                }
            }
        },
    )
}

/** Startpunkt frei auf der Karte antippen. Er springt auf die nächste Piste oder Station. */
@Composable
private fun StartMapPicker(resort: Resort, onDismiss: () -> Unit, onChoose: (NavigationOrigin) -> Unit) {
    val c = LocalContext.current.container
    val scope = rememberCoroutineScope()
    var picked by remember { mutableStateOf<NavigationOrigin?>(null) }
    var missed by remember { mutableStateOf(false) }
    LaunchedEffect(resort) { c.navigation.prepare(resort) }
    // Als Dialog über der Navi: So bleiben Ziel und Route dahinter stehen.
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(AppColors.page)) {
            ScreenHeader("Auf der Karte wählen", onBack = onDismiss)
            Box(Modifier.weight(1f).fillMaxWidth()) {
                ResortMap(resort, Modifier.fillMaxSize(), coveredBottom = 0.2f, marker = picked?.point, onTap = { p ->
                    scope.launch {
                        val entry = c.navigation.prepare(resort).entry(p)
                        missed = entry == null
                        picked = entry?.let { NavigationOrigin(it.point, it.key?.let { key -> "Punkt bei ${resort.titleForGroup(key)}" } ?: "Punkt auf der Karte") }
                    }
                })
                Box(Modifier.align(Alignment.BottomCenter).padding(Spacing.m)) {
                    AppCard(padding = Spacing.m, radius = Radius.xl) {
                        val origin = picked
                        Text(
                            origin?.title ?: if (missed) "Hier ist keine Piste. Tipp näher an eine Piste oder einen Lift." else "Tipp auf die Stelle, an der du losfährst.",
                            Modifier.fillMaxWidth(), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, textAlign = TextAlign.Center,
                        )
                        if (origin != null) PrimaryButton("Hier starten", icon = Icons.Filled.Place) { onChoose(origin) }
                        Text(com.greg.skitracker.core.map.MapStyle.SHORT_ATTRIBUTION, style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary, maxLines = 1)
                    }
                }
            }
        }
    }
}

private class Destination(val key: String, val title: String, val isLift: Boolean, val color: Color, val place: ResortPlace? = null) {
    val goal: NavigationService.Goal get() = place?.let { NavigationService.Goal.Point(it.point, it.title) } ?: NavigationService.Goal.Group(key)
}

/** Vorschau einer Route: Karte mit der Linie, Zusammenfassung und die Schritte. */
/** [startsHere]: beginnt am eigenen Standort, dann gelten Uhrzeit und Betriebsschluss. */
@Composable
private fun RoutePreview(resort: Resort, route: SkiRoute, goalKey: String?, startsHere: Boolean, onStart: () -> Unit, onClose: () -> Unit) {
    val track = remember(route) {
        val points = route.line.mapIndexed { i, p -> TrackPoint(i.toDouble(), p, 0.0, 0.0, 5.0) }
        MapTrack(points, emptyList(), points.size)
    }
    // Steilstes Stück je Pistenschritt, Prozent auf 100 m; nur der gefahrene Teil
    val c = LocalContext.current.container
    val steepest by produceState<Map<Int, Double>>(emptyMap(), route) {
        value = emptyMap()
        value = withContext(Dispatchers.Default) {
            val terrain = c.terrain(resort.id) ?: return@withContext emptyMap()
            route.steps.filter { it.kind is SkiRoute.Step.Kind.Piste }
                .mapNotNull { step -> PisteProfile.along(step.line, terrain)?.let { step.index to it.steepest } }.toMap()
        }
    }
    val status by c.resortStatus.status.collectAsState()
    val timetable by produceState<RouteTimetable?>(null, route, goalKey, startsHere, status) {
        while (startsHere) {
            value = RouteTimetable.today(route, goalKey = goalKey, at = System.currentTimeMillis() / 1000.0, hours = c.resortStatus.hours, status = status)
            delay(60_000)
        }
        value = null
    }
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
        timetable?.riskText?.let { Banner(it, AppColors.danger, Icons.Filled.Schedule) }
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Text("Ziel", style = AppText.eyebrow, color = AppColors.textSecondary)
                Text(route.goalTitle, style = AppText.title, color = AppColors.textPrimary, maxLines = 2)
            }
            RoundIconButton(Icons.Filled.Close, "Andere Route", onClose, size = 36.dp)
        }
        PrimaryButton("Los geht's", Modifier.fillMaxWidth(), Icons.Filled.Navigation, onClick = onStart)
        Box(Modifier.fillMaxWidth().height(220.dp).clip(RoundedCornerShape(Radius.m)).border(1.5.dp, AppColors.outline, RoundedCornerShape(Radius.m))) {
            ResortMap(resort, Modifier.fillMaxSize(), track = track, fitToTrack = true, embedded = true, overlays = MapOverlays(route = route.line))
        }
        TileGrid(
            3,
            listOf(
                { m -> StatTile("Zeit", "${(route.time / 60).roundToInt()} min", m, icon = Icons.Filled.Schedule) },
                { m -> StatTile("Strecke", Format.distance(route.distance), m, icon = Icons.Filled.Straighten) },
                { m -> StatTile("Lifte", "${route.liftCount}", m, icon = Icons.Filled.Workspaces) },
            ),
        )
        AppCard(padding = Spacing.m) {
            for (step in route.steps) {
                RouteStepRow(step, steepest = steepest[step.index])
                HorizontalDivider(color = AppColors.stroke)
            }
            Row(Modifier.padding(vertical = Spacing.s), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Box(Modifier.width(36.dp), contentAlignment = Alignment.Center) { Icon(Icons.Filled.SportsScore, null, tint = AppColors.textPrimary) }
                Text("Ankunft: ${route.goalTitle}", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                timetable?.let { Text("ca. ${RouteTimetable.clock(it.arrival)}", fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary) }
            }
        }
    }
}

val SkiRoute.Step.icon: ImageVector
    get() = when (kind) {
        SkiRoute.Step.Kind.Lift -> Icons.Filled.Workspaces
        SkiRoute.Step.Kind.Walk -> Icons.AutoMirrored.Filled.DirectionsWalk
        is SkiRoute.Step.Kind.Piste -> when (turn) {
            SkiRoute.Turn.LEFT -> Icons.AutoMirrored.Filled.KeyboardArrowLeft
            SkiRoute.Turn.RIGHT -> Icons.AutoMirrored.Filled.KeyboardArrowRight
            SkiRoute.Turn.STRAIGHT -> Icons.Filled.ArrowUpward
        }
    }

val SkiRoute.Step.instruction: String
    get() = when (kind) {
        SkiRoute.Step.Kind.Lift -> "Nimm den Lift"
        SkiRoute.Step.Kind.Walk -> "Zu Fuß weiter"
        is SkiRoute.Step.Kind.Piste -> when (turn) {
            SkiRoute.Turn.LEFT -> "Links auf"
            SkiRoute.Turn.RIGHT -> "Rechts auf"
            SkiRoute.Turn.STRAIGHT -> "Weiter auf"
        }
    }

/** Ein Schritt der Route: Symbol (Richtung oder Lift), Strecke groß, „Links auf Piste 14“. */
@Composable
fun RouteStepRow(step: SkiRoute.Step, highlighted: Boolean = false, steepest: Double? = null) {
    Row(
        Modifier.fillMaxWidth().background(if (highlighted) AppColors.markerSoft else Color.Transparent).padding(vertical = Spacing.s),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Box(
            Modifier.size(36.dp).background(if (step.kind == SkiRoute.Step.Kind.Lift) AppColors.marker else AppColors.field, RoundedCornerShape(10.dp)),
            contentAlignment = Alignment.Center,
        ) { Icon(step.icon, null, tint = AppColors.ink, modifier = Modifier.size(20.dp)) }
        Column(Modifier.weight(1f)) {
            Text(step.instruction, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                (step.kind as? SkiRoute.Step.Kind.Piste)?.let { PisteDot(it.difficulty.color, 10.dp) }
                Text(step.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
            }
            steepest?.let {
                Text(
                    "am steilsten ${it.roundToInt()} %", fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                    color = if (PisteProfile.Steepness.of(it) == PisteProfile.Steepness.STEEP) AppColors.textPrimary else AppColors.textSecondary,
                )
            }
        }
        Column(horizontalAlignment = Alignment.End) {
            Text(Format.distance(step.distance), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
            Text("${maxOf(1, (step.time / 60).roundToInt())} min", fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textTertiary)
        }
    }
}

// MARK: Lifte

@Composable
private fun LiftsPage(resort: Resort, totals: SeasonTotals?) {
    val nav = navigator
    val t = totals
    PageScroll(state = if (t == null) rememberScrollState() else LocalContext.current.container.router.liftsScroll) {
        if (t == null) {
            Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            return@PageScroll
        }
        if (t.waits.liftRides > 0) {
            AppCard(fill = AppColors.violetSoft, onClick = { nav.push(Screen.WaitTimes) }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                        Text("Wartezeiten", style = AppText.eyebrow, color = AppColors.ink.copy(alpha = 0.7f))
                        BigNumber(formatted = Format.hoursMinutes(t.waits.total), style = AppText.metric, color = AppColors.ink)
                        Text("an ${t.waits.liftRides} Liftfahrten angestanden", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.ink)
                    }
                    Icon(Icons.Filled.HourglassBottom, null, tint = AppColors.ink, modifier = Modifier.size(34.dp))
                }
            }
        }
        val rows = t.records.lifts.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
        SectionTitle("Deine Lifte")
        if (rows.isEmpty()) {
            DoodleEmptyState(DoodleKind.GONDOLA, "Noch keine Liftfahrt", "Nach dem ersten Lift steht er hier mit Zählstrich.", blob = AppColors.violetSoft)
            return@PageScroll
        }
        val maxCount = rows.maxOf { it.value }.coerceAtLeast(1)
        AppCard(padding = Spacing.m) {
            for ((key, count) in rows) {
                Row(Modifier.fillMaxWidth().pressable { nav.push(Screen.Element(key)) }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Box(Modifier.size(30.dp).background(AppColors.gradient(AppColors.cobalt), CircleShape), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Workspaces, null, tint = AppColors.onAccent, modifier = Modifier.size(16.dp))
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(resort.titleForGroup(key), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                        BoxWithConstraints(Modifier.fillMaxWidth().height(6.dp)) {
                            Box(Modifier.width(maxOf(6.dp, maxWidth * (count.toFloat() / maxCount))).fillMaxHeight().background(AppColors.cobalt, CircleShape))
                        }
                    }
                    Text("$count×", fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                }
            }
        }
    }
}

/** Pisten-Sammlung: alle Pisten nach Farbe, gefahren oder nicht, dazu Abzeichen. */
@Composable
fun PisteCollectionScreen() {
    val nav = navigator
    val totals = rememberSeasonTotals()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Pisten-Sammlung", onBack = { nav.pop() })
        val col = totals?.collection
        if (col == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.accent) }
            return@Column
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            AppCard {
                Text("${col.drivenCount} von ${col.items.size} Pisten gefahren", fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                SectionTitle("Abzeichen")
                for (b in col.badges) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        Icon(if (b.achieved) Icons.Filled.Verified else Icons.Filled.Lock, null, tint = if (b.achieved) AppColors.record else AppColors.textTertiary)
                        Column(Modifier.weight(1f)) {
                            Text(b.title, fontWeight = FontWeight.Medium, color = if (b.achieved) AppColors.textPrimary else AppColors.textSecondary)
                            Text(b.detail, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
                        }
                        b.progress?.let { if (!b.achieved) Text("${(it * 100).roundToInt()} %", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary) }
                    }
                }
            }
            for (level in PisteCollection.Level.entries) {
                val items = col.items(level)
                if (items.isEmpty()) continue
                AppCard {
                    SectionTitle(
                        when (level) {
                            PisteCollection.Level.BLUE -> "Blau"
                            PisteCollection.Level.RED -> "Rot"
                            PisteCollection.Level.BLACK -> "Schwarz"
                            PisteCollection.Level.ROUTE -> "Skirouten"
                        },
                    ) { Text("${items.count { it.driven }}/${items.size}", color = AppColors.textSecondary) }
                    for (item in items) {
                        Row(Modifier.fillMaxWidth().clickable { nav.push(Screen.Element(item.key)) }.padding(vertical = Spacing.xxs), verticalAlignment = Alignment.CenterVertically) {
                            Dot(if (item.driven) item.difficulty.color else AppColors.snowShade)
                            Spacer(Modifier.width(Spacing.s))
                            Text(item.title, Modifier.weight(1f), color = if (item.driven) AppColors.textPrimary else AppColors.textTertiary)
                            if (item.driven) Text("${item.count}×", color = AppColors.textSecondary)
                        }
                    }
                }
            }
        }
    }
}

/** Wartezeiten an den Liften: nach Lift und nach Uhrzeit. */
@Composable
fun WaitTimesScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val totals = rememberSeasonTotals()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Wartezeiten", onBack = { nav.pop() })
        val w = totals?.waits ?: return@Column
        val resort = c.defaultResort
        Column(Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            AppCard {
                ValueRow("Angestanden insgesamt", Format.hoursMinutes(w.total))
                ValueRow("Liftfahrten", "${w.liftRides}")
                val quiet = w.quietestHours()
                if (quiet.isNotEmpty()) ValueRow("Ruhigste Zeit", quiet.joinToString(", ") { "$it–${it + 1} Uhr" })
            }
            if (w.byHour.isNotEmpty()) {
                AppCard {
                    SectionTitle("Nach Uhrzeit (Ø)")
                    HourBars(w.byHour)
                }
            }
            AppCard {
                SectionTitle("Nach Lift")
                for (l in w.lifts) {
                    Row(Modifier.fillMaxWidth().clickable { nav.push(Screen.Element(l.key)) }) {
                        ValueRow(resort?.titleForGroup(l.key) ?: l.key, "Ø ${Format.duration(l.average)} · " + if (l.count == 1) "1 Fahrt" else "${l.count} Fahrten")
                    }
                }
            }
        }
    }
}

@Composable
private fun HourBars(byHour: Map<Int, Double>) {
    val hours = (8..17).toList()
    val max = (byHour.values.maxOrNull() ?: 1.0).coerceAtLeast(1.0)
    Row(Modifier.fillMaxWidth().height(120.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (h in hours) {
            val v = byHour[h] ?: 0.0
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.fillMaxWidth().height((90 * v / max).dp.coerceAtLeast(2.dp)).clip(RoundedCornerShape(3.dp)).background(AppColors.queue.copy(alpha = if (v > 0) 0.8f else 0.15f)))
                Text("$h", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
            }
        }
    }
}

/** So groß erscheint der Plan mindestens, wenn er zum eigenen Standort springt. */
private const val PLAN_LOCATE_SCALE = 3f

/** Pistenplan als zoombares Bild, mit deinem Standort (Passpunkte aus `<id>.pistenplan.json`). */
@Composable
fun PistePlanScreen(
    embedded: Boolean = false,
    bare: Boolean = false,
    /** Gruppe der angetippten Piste; ihre Nummern bekommen einen Ring. */
    selected: String? = null,
    /** Wird die Zahl größer, rückt der eigene Standort groß in die Mitte. */
    centerRequest: Int = 0,
    /** Vollbild: Der Plan füllt immer die ganze Fläche, ohne schwarze Streifen. */
    fillsScreen: Boolean = false,
    /** Ob der eigene Standort auf dem Plan liegt. */
    onLocated: (Boolean) -> Unit = {},
    /** null: das Blatt erscheint über dem Plan selbst. */
    onSelect: ((String) -> Unit)? = null,
) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val resort = c.defaultResort
    val image by produceState<Pair<ImageBitmap, PlanProjection?>?>(null, resort?.id) {
        value = resort?.let { r ->
            withContext(Dispatchers.IO) {
                val file = c.assets.pistePlanImage(r.id) ?: return@withContext null
                val bmp = BitmapFactory.decodeFile(file.absolutePath) ?: return@withContext null
                bmp.asImageBitmap() to c.assets.planGeoreference(r.id)?.let { PlanProjection.create(it) }
            }
        }
    }
    val me = rememberMyLocation(context)
    val currentMe by androidx.compose.runtime.rememberUpdatedState(me)
    var heading by remember { mutableStateOf<Double?>(null) }
    LifecycleResumeEffect(Unit) {
        val sensor = HeadingSensor(context, { currentMe }) { heading = it }
        sensor.start()
        onPauseOrDispose { sensor.stop() }
    }
    SunUpdates()
    val sunSnapshot = rememberSunOverlay()
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var boxSize by remember { mutableStateOf(IntSize.Zero) }
    var own by remember { mutableStateOf<String?>(null) }
    val ringed = selected ?: own
    val currentSelect by androidx.compose.runtime.rememberUpdatedState(onSelect ?: { own = it })
    val here = image?.second?.let { plan -> me?.takeIf(plan::covers)?.let(plan::imagePoint) }
    LaunchedEffect(here != null) { onLocated(here != null) }
    DisposableEffect(Unit) { onDispose { onLocated(false) } }
    val fills by androidx.compose.runtime.rememberUpdatedState(fillsScreen)
    // Größe des eingepassten Bilds bei Zoom 1
    fun fitted(): Offset? {
        val bmp = image?.first ?: return null
        if (boxSize.width == 0 || boxSize.height == 0) return null
        val s = minOf(boxSize.width / bmp.width.toFloat(), boxSize.height / bmp.height.toFloat())
        return Offset(bmp.width * s, bmp.height * s)
    }
    /** Im Vollbild nie kleiner als die Fläche und nie über den Rand hinaus. */
    fun place(newScale: Float, newOffset: Offset) {
        val size = fitted()
        if (!fills || size == null) { scale = newScale.coerceIn(1f, 8f); offset = newOffset; return }
        val cover = maxOf(boxSize.width / size.x, boxSize.height / size.y)
        scale = newScale.coerceIn(cover, maxOf(8f, cover))
        val x = maxOf(0f, (size.x * scale - boxSize.width) / 2)
        val y = maxOf(0f, (size.y * scale - boxSize.height) / 2)
        offset = Offset(newOffset.x.coerceIn(-x, x), newOffset.y.coerceIn(-y, y))
    }
    // Beim Öffnen des Vollbilds, wenn sich die Fläche ändert, und wenn das Blatt einer Piste wieder zu ist.
    LaunchedEffect(fillsScreen, boxSize, image != null, ringed == null) { if (fillsScreen && ringed == null) place(scale, offset) }
    // Nur auf einen neuen Tipp hin, nicht wenn der Plan später wieder erscheint.
    var handledRequest by remember { mutableStateOf(centerRequest) }
    LaunchedEffect(centerRequest) {
        if (centerRequest == handledRequest) return@LaunchedEffect
        handledRequest = centerRequest
        val g = image?.second?.georeference ?: return@LaunchedEffect
        val p = here ?: return@LaunchedEffect
        val s = minOf(boxSize.width / g.width.toFloat(), boxSize.height / g.height.toFloat())
        // Abstand des Standorts von der Bildmitte; genau so weit muss der Plan zurück.
        val aside = Offset((p.x - g.width / 2.0).toFloat(), (p.y - g.height / 2.0).toFloat()) * s
        val fromScale = scale
        val from = offset
        val toScale = maxOf(scale, PLAN_LOCATE_SCALE)
        animate(0f, 1f, animationSpec = tween(350)) { t, _ ->
            scale = fromScale + (toScale - fromScale) * t
            offset = from + (-aside * toScale - from) * t
        }
    }
    // Die Nummer rückt über das Blatt.
    LaunchedEffect(ringed, boxSize) {
        val g = image?.second?.georeference ?: return@LaunchedEffect
        if (ringed == null || boxSize.height == 0) return@LaunchedEffect
        val w = boxSize.width.toFloat()
        val h = boxSize.height.toFloat()
        val s = minOf(w / g.width.toFloat(), h / g.height.toFloat())
        val spots = g.labels.orEmpty().filter { it.groupKey == ringed }.map { l ->
            val content = Offset((w - g.width.toFloat() * s) / 2 + l.x.toFloat() * s, (h - g.height.toFloat() * s) / 2 + l.y.toFloat() * s)
            (content - Offset(w / 2, h / 2)) * scale + Offset(w / 2, h / 2) + offset
        }
        val nearest = spots.minByOrNull { (it - Offset(w / 2, h / 3)).getDistance() } ?: return@LaunchedEffect
        val lowest = h * (1 - com.greg.skitracker.core.map.MapHighlight.SHEET_FRACTION) - 40 * context.resources.displayMetrics.density
        if (nearest.y > lowest) offset = offset.copy(y = offset.y + h * 0.35f - nearest.y)
    }
    Column(Modifier.fillMaxSize()) {
        if (!embedded) ScreenHeader("Pistenplan", onBack = { nav.pop() })
        val (bmp, projection) = image ?: run {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.accent) }
            return@Column
        }
        Box(
            Modifier.fillMaxSize().background(Color.Black).onSizeChanged { boxSize = it }
                .pointerInput(Unit) {
                    detectTransformGestures { _, pan, zoom, _ ->
                        place(scale * zoom, offset + pan)
                    }
                }
                .pointerInput(projection) {
                    // Antippen: die nächste Pistennummer (Fangradius 30 dp) öffnet ihr Blatt.
                    detectTapGestures { tap ->
                        val g = projection?.georeference ?: return@detectTapGestures
                        val w = size.width.toFloat()
                        val h = size.height.toFloat()
                        val center = Offset(w / 2, h / 2)
                        val content = (tap - center - offset) / scale + center
                        val s = minOf(w / g.width.toFloat(), h / g.height.toFloat())
                        val dx = (w - g.width.toFloat() * s) / 2
                        val dy = (h - g.height.toFloat() * s) / 2
                        val radius = 30.dp.toPx() / scale / s
                        val label = g.label(((content.x - dx) / s).toDouble(), ((content.y - dy) / s).toDouble(), radius.toDouble())
                            ?: return@detectTapGestures
                        if (resort?.pisteForGroup(label.groupKey) != null) currentSelect(label.groupKey)
                    }
                },
        ) {
            Box(Modifier.fillMaxSize().graphicsLayer { scaleX = scale; scaleY = scale; translationX = offset.x; translationY = offset.y }) {
                Image(bmp, "Pistenplan", Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
                // Nummern sonniger Pisten: Ring in Mint, innen frei, damit die Nummer lesbar bleibt
                val g0 = projection?.georeference
                val sunny = sunSnapshot?.takeIf { it.resortID == resort?.id }?.let { snap ->
                    g0?.labels.orEmpty().filter { it.groupKey in snap.sunnyGroups }
                }.orEmpty()
                if (g0 != null && sunny.isNotEmpty()) {
                    Canvas(Modifier.fillMaxSize()) {
                        val s = minOf(size.width / g0.width.toFloat(), size.height / g0.height.toFloat())
                        val dx = (size.width - g0.width.toFloat() * s) / 2
                        val dy = (size.height - g0.height.toFloat() * s) / 2
                        val inner = 19f * s
                        val outer = maxOf(34f * s, 7.dp.toPx() / scale)
                        val ring = (outer + inner) / 2
                        for (l in sunny) {
                            val c = Offset(dx + l.x.toFloat() * s, dy + l.y.toFloat() * s)
                            drawCircle(AppColors.sunMark.copy(alpha = 0.72f), ring, c, style = Stroke(outer - inner))
                            drawCircle(AppColors.ink, inner, c, style = Stroke(1.2.dp.toPx() / scale))
                            drawCircle(AppColors.ink, outer, c, style = Stroke(1.2.dp.toPx() / scale))
                        }
                    }
                }
                val rings = g0?.labels.orEmpty().filter { it.groupKey == ringed }
                if (g0 != null && rings.isNotEmpty()) {
                    Canvas(Modifier.fillMaxSize()) {
                        val s = minOf(size.width / g0.width.toFloat(), size.height / g0.height.toFloat())
                        val dx = (size.width - g0.width.toFloat() * s) / 2
                        val dy = (size.height - g0.height.toFloat() * s) / 2
                        for (l in rings) {
                            drawCircle(AppColors.cobalt, maxOf(36f * s, 14.dp.toPx() / scale), Offset(dx + l.x.toFloat() * s, dy + l.y.toFloat() * s),
                                style = Stroke(maxOf(12f * s, 5.dp.toPx() / scale)))
                        }
                    }
                }
                val p = me
                if (p != null && projection != null && projection.covers(p) && boxSize.width > 0) {
                    val ip = projection.imagePoint(p)
                    val g = projection.georeference
                    Canvas(Modifier.fillMaxSize()) {
                        // Bild ist mit „Fit“ eingepasst: Maßstab und Rand wie ContentScale.Fit.
                        val s = minOf(size.width / g.width.toFloat(), size.height / g.height.toFloat())
                        val dx = (size.width - g.width.toFloat() * s) / 2
                        val dy = (size.height - g.height.toFloat() * s) / 2
                        val center = Offset(dx + ip.x.toFloat() * s, dy + ip.y.toFloat() * s)
                        // Nur hier gelesen: Eine neue Richtung zeichnet nur den Punkt neu, nicht den Plan.
                        heading?.let { h ->
                            val r = MeCone.RADIUS.dp.toPx() / scale
                            val blue = Color(MeCone.COLOR)
                            drawArc(
                                Brush.radialGradient(listOf(blue.copy(alpha = 0.6f), blue.copy(alpha = 0f)), center, r),
                                (projection.imageAngle(h, p) - 90 - MeCone.SWEEP / 2).toFloat(), MeCone.SWEEP, true,
                                center - Offset(r, r), Size(2 * r, 2 * r),
                            )
                        }
                        drawCircle(Color(0x331C7ED6), 18.dp.toPx() / scale, center)
                        drawCircle(Color.White, 8.dp.toPx() / scale, center)
                        drawCircle(Color(0xFF1C7ED6), 6.dp.toPx() / scale, center)
                    }
                }
            }
            if (!bare) {
                Box(Modifier.align(Alignment.TopStart).padding(12.dp)) { SunChip() }
                Box(Modifier.align(Alignment.TopEnd).padding(12.dp)) { SunButton(dark = true) }
                SunTimePanel(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(Spacing.m))
            }
            if (onSelect == null) com.greg.skitracker.features.map.ElementSheet(own, { own = null }, {})
        }
    }
}
