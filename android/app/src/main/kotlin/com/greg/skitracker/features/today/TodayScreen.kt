package com.greg.skitracker.features.today

import com.greg.skitracker.features.map.color
import com.greg.skitracker.features.map.icon
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.app.AppRouter
import com.greg.skitracker.designsystem.Sticker
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.zIndex
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.material.icons.filled.Science
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.border
import androidx.compose.material.icons.filled.Info
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.ui.unit.sp
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Doodle
import com.greg.skitracker.designsystem.DoodleKind
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.RunsBarChart
import com.greg.skitracker.designsystem.title
import com.greg.skitracker.core.power.PowerSettings
import androidx.compose.material.icons.filled.BatteryAlert
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DirectionsWalk
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.LocationSearching
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.Close
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.activity.compose.LocalActivity
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.compose.material.icons.filled.Fullscreen
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.LocalHospital
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.GpsFixed
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.LocationOff
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.DisposableEffect
import com.greg.skitracker.core.map.MapOverlays
import com.greg.skitracker.features.crew.rememberFriendPins
import com.greg.skitracker.features.profile.homePin
import com.greg.skitracker.features.map.rememberMyLocation
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.MainActivity
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.matching.MapSelection
import com.greg.skitracker.core.power.AutoStopRule
import com.greg.skitracker.core.session.TrackingSession
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.FrostChip
import com.greg.skitracker.designsystem.MapControlButton
import com.greg.skitracker.designsystem.MapLayerToggle
import com.greg.skitracker.designsystem.MapMenu
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.Stat
import com.greg.skitracker.designsystem.activityTitle
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.features.map.FollowMode
import com.greg.skitracker.features.map.LocalMainMap
import com.greg.skitracker.features.map.MainMap
import com.greg.skitracker.features.map.SunButton
import com.greg.skitracker.features.map.SunChip
import com.greg.skitracker.features.map.SunTimePanel
import com.greg.skitracker.features.map.SunUpdates
import com.greg.skitracker.features.map.rememberSunOverlay
import com.greg.skitracker.features.weather.WeatherStrip
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/**
 * Heute: die Karte des Skigebiets mit deinem Track, darüber die Live-Tafel (wie `TodayView.swift`).
 * Vor dem Start zeigt die Tafel Wetter und den Start-Knopf, während der Aufnahme Tempo und Tageswerte.
 * „Mehr“ klappt alle Werte, Technik und die bisherigen Fahrten auf.
 */
@Composable
fun TodayScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val live by c.tracking.live.collectAsState()
    val days by c.store.days.collectAsState()
    val source by c.settings.source.collectAsState()
    val power by c.settings.power.collectAsState()
    val weather by c.weather.weather.collectAsState()
    val finished = days.filter { !it.isActive }

    var expanded by rememberSaveable { mutableStateOf(false) }
    var minimized by rememberSaveable { mutableStateOf(false) }
    var confirmStop by remember { mutableStateOf(false) }
    var follow by remember { mutableStateOf(FollowMode.OFF) }
    var hideTrack by rememberSaveable { mutableStateOf(false) }
    var selectedDayID by rememberSaveable { mutableStateOf<String?>(null) }
    var trackMenu by remember { mutableStateOf(false) }
    var menuOpen by remember { mutableStateOf(false) }
    // Pistenplan: Zähler rückt den eigenen Standort in die Mitte; den Knopf gibt es nur, wenn man auf dem Plan ist.
    var planCenter by remember { mutableStateOf(0) }
    var isOnPlan by remember { mutableStateOf(false) }
    // So weit reichen Knöpfe und Navigation oben herunter, der Kompass der Karte steht darunter.
    var topHeight by remember { mutableIntStateOf(0) }
    val finishing by c.isFinishing.collectAsState()
    var boardPage by rememberSaveable { mutableStateOf(BoardPage.LIVE) }
    var selectedRun by remember { mutableStateOf<Int?>(null) }
    if (!live.isRecording && expanded) expanded = false
    // Angetippte Piste, Lift, Hütte oder WC: das Blatt liegt über der Karte, sie bleibt bedienbar.
    var element by rememberSaveable { mutableStateOf<String?>(null) }
    var profileMarker by remember { mutableStateOf<com.greg.skitracker.core.domain.GeoPoint?>(null) }
    val highlight = remember(element, c.defaultResort) { 
        element?.let { key ->
            c.places.firstOrNull { it.key == key }?.let { com.greg.skitracker.core.map.MapHighlight.of(it) }
                ?: c.defaultResort?.let { com.greg.skitracker.core.map.MapHighlight.of(key, it) }
        }
    }
    // Heute geschlossene Pisten und Lifte sind blass.
    val status by c.resortStatus.status.collectAsState()
    val closed = status?.takeIf { it.isFresh(System.currentTimeMillis() / 1000.0) }?.closedGroups ?: emptySet()
    val faded = remember(closed, c.defaultResort) {
        val resort = c.defaultResort
        if (resort == null || closed.isEmpty()) emptyList()
        else resort.pistes.filter { !it.isArea && it.groupKey in closed }.map { it.line } + resort.lifts.filter { it.groupKey in closed }.map { it.line }
    }
    LaunchedEffect(c.router.mapTarget) { c.router.mapTarget?.let { element = it; c.router.mapTarget = null } }
    // Wichtigeres schließt das Blatt sofort; ein anderer Bildschirm oder Tab verlässt „Heute“ ohnehin.
    LaunchedEffect(live.fallAlert != null) { if (live.fallAlert != null) element = null }
    val takePhoto = com.greg.skitracker.features.history.rememberPhotoCamera(live.activeDayID)
    val navState by c.navigation.state.collectAsState()
    val friendPins = rememberFriendPins()
    val home by c.settings.home.collectAsState()
    val homePin = remember(home) { homePin(home) }
    DisposableEffect(Unit) {
        c.crew.startLive()
        onDispose { c.crew.stopLive() }
    }
    // Neuer Standort für die Navigation: aus der Aufnahme, sonst vom Standort-Dienst.
    val myLocation = if (navState.isActive && !live.isRecording) rememberMyLocation(context) else null
    LaunchedEffect(navState.isActive, live.trackRevision, myLocation) {
        if (!navState.isActive) return@LaunchedEffect
        val p = if (live.isRecording) c.tracking.livePoints().lastOrNull()?.coordinate else myLocation
        p?.let { c.navigation.update(it) }
    }

    // Track auf der Karte: live, ein gewählter Tag oder der letzte Tag.
    val showLive = live.isRecording && selectedDayID == null
    val selectedDay = when {
        hideTrack || showLive -> null
        selectedDayID != null -> finished.firstOrNull { it.id == selectedDayID }
        else -> finished.firstOrNull()
    }
    val mainMap = LocalMainMap.current
    val dayTrack by produceState(mainMap.track(selectedDay), selectedDay) {
        value = selectedDay?.let { d ->
            // Die Karte bleibt bestehen: `revision` muss sich auch ändern, wenn nur die Abschnitte korrigiert wurden.
            mainMap.track(d) ?: withContext(Dispatchers.IO) { MapTrack(c.store.points(d), c.store.segments(d), d.hashCode(), topSpeed = d.maxSpeed) }
                .also { mainMap.remember(d, it) }
        }
    }
    val track = when {
        hideTrack -> null
        showLive -> remember(live.trackRevision, live.activeDayID) { MapTrack(c.tracking.livePoints(), live.segments, live.trackRevision, isLive = true) }
        else -> dayTrack
    }

    // Kommt man ohne Lift heim, gibt es nichts zu beachten.
    val wayHomeState by c.wayHome.state.collectAsState()
    val wayHomeNeedsLift = wayHomeState.info.let { it == null || it.lift != null }

    SunUpdates()
    val sunOverlay = rememberSunOverlay()
    val sunPreview by c.sun.preview.collectAsState()
    // Zeitregler offen: Tafel einklappen, damit die Karte sichtbar bleibt.
    LaunchedEffect(sunPreview == null) { if (sunPreview != null) minimized = true }
    // Ein Blatt oder der Wechsel zwischen Karte und Pistenplan schließt das Kartenmenü.
    LaunchedEffect(element, c.router.mapMode, live.fallAlert != null) { menuOpen = false }
    BackHandler(menuOpen) { menuOpen = false }
    val places = remember(source.mapHuts, source.mapToilets, c.places) {
        c.places.filter { (it.kind == ResortPlace.Kind.HUT && source.mapHuts) || (it.kind == ResortPlace.Kind.TOILET && source.mapToilets) }
    }
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
        // Griff, Knopf und obere Leiste: So viel braucht die Tafel außer ihrem Inhalt.
        val contentMax = (maxHeight - 250.dp).coerceAtLeast(120.dp)
        val resort = c.defaultResort
        val full = c.router.fullscreen
        val plan = c.router.mapMode == com.greg.skitracker.app.AppRouter.MapMode.PLAN
        if (resort != null && plan) {
            com.greg.skitracker.features.mountain.PistePlanScreen(
                embedded = true, bare = true, selected = element, centerRequest = planCenter, fillsScreen = full, onLocated = { isOnPlan = it },
            ) { element = it }
        } else if (resort != null) {
            // Gezeichnet wird sie im Hauptgerüst unter diesem Bildschirm, siehe `MainMap`.
            mainMap.show(MainMap.Content(
                resort, track = track, follow = follow, onFollowChange = { follow = it }, marker = profileMarker,
                overlays = MapOverlays(route = navState.route?.line ?: emptyList(), friends = friendPins + listOfNotNull(homePin), sun = sunOverlay, faded = faded, places = places, highlight = highlight),
                onSelect = { sel -> element = selectionKey(sel) },
                onPlace = { element = it.key },
                showsCompass = !full, compassTop = topHeight,
            ))
        } else {
            Box(Modifier.fillMaxSize().background(AppColors.skyLow))
        }

        // Start und Ende eines Skitags, Sturz-Hinweis und Notfall beenden das Vollbild, ebenso die Zurück-Taste.
        LaunchedEffect(live.isRecording, live.fallAlert != null) { c.router.fullscreen = false }
        BackHandler(full) { c.router.fullscreen = false }
        if (full) {
            HideSystemBars()
            Box(Modifier.align(Alignment.TopEnd).windowInsetsPadding(WindowInsets.displayCutout).padding(horizontal = Spacing.l, vertical = Spacing.s)) {
                RoundIconButton(Icons.Filled.Close, "Vollbild schließen", { c.router.fullscreen = false })
            }
            return@BoxWithConstraints
        }

        // Heller Verlauf unter der Statusleiste, sonst stehen Ortsnamen der Karte hinter Uhrzeit und Empfang.
        Box(Modifier.fillMaxWidth().background(Brush.verticalGradient(0f to AppColors.page.copy(alpha = 0.95f), 0.7f to AppColors.page.copy(alpha = 0.8f), 1f to AppColors.page.copy(alpha = 0f)))) {
            Spacer(Modifier.statusBarsPadding().height(Spacing.m))
        }

        // Obere Leiste, darunter die Führung der Navigation. Das ausgefahrene Kartenmenü liegt darüber.
        Column(Modifier.fillMaxWidth().zIndex(if (menuOpen) 1f else 0f).onSizeChanged { topHeight = it.height }.statusBarsPadding()) {
        // Feste Höhe: Ohne Zahnrad (Blatt offen) rutscht darunter nichts hoch.
        Row(Modifier.fillMaxWidth().padding(horizontal = Spacing.l).padding(top = Spacing.s).heightIn(min = 44.dp + Sticker.offset), verticalAlignment = Alignment.CenterVertically) {
            if (resort != null) Box(Modifier.width(250.dp).background(AppColors.surface, CircleShape).border(Sticker.border, AppColors.outline, CircleShape)) {
                GroupPicker(c.router.mapMode, listOf(AppRouter.MapMode.MAP to "Karte", AppRouter.MapMode.PLAN to "Pistenplan"), { c.router.mapMode = it })
            }
            Spacer(Modifier.weight(1f))
            if (element == null) RoundIconButton(Icons.Filled.Settings, "Einstellungen", { nav.push(Screen.Settings) })
        }
        Row(Modifier.fillMaxWidth().zIndex(1f).padding(horizontal = Spacing.l, vertical = Spacing.s), horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            RoundIconButton(Icons.Filled.LocalHospital, "Notfall", { nav.push(Screen.Emergency) }, tint = AppColors.danger)
            Column(Modifier.weight(1f).padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                live.poorReception?.let { FrostChip("GPS ±${Format.distance(it)}", Icons.Filled.GpsFixed) }
                // Vor dem Start steht das Wetter schon auf der Tafel.
                if (live.isRecording) weather?.let { FrostChip("${it.summit.current.temperature.roundToInt()}° am Berg", Icons.Filled.Thermostat) }
                if (resort != null) SunChip()
            }
            // Alles, was die Karte kann, hinter einem Knopf. Auf dem Pistenplan nur, was es dort gibt.
            if (resort != null) Box {
                MapMenu(menuOpen, { menuOpen = !menuOpen }, buttons = buildList {
                    if (!plan) {
                        add {
                            MapControlButton(
                                when (follow) {
                                    FollowMode.OFF -> Icons.Filled.LocationSearching
                                    FollowMode.FOLLOW -> Icons.Filled.MyLocation
                                    FollowMode.HEADING -> Icons.Filled.Explore
                                },
                                when (follow) {
                                    FollowMode.OFF -> "Mein Standort"
                                    FollowMode.FOLLOW -> "Karte folgt dem Standort"
                                    FollowMode.HEADING -> "Karte dreht mit der Blickrichtung"
                                },
                                tint = if (follow == FollowMode.OFF) AppColors.textPrimary else AppColors.accent,
                            ) {
                                follow = follow.next
                            }
                        }
                        if (c.places.isNotEmpty()) {
                            add {
                                MapLayerToggle("Restaurants auf der Karte", ResortPlace.Kind.HUT.icon, source.mapHuts, ResortPlace.Kind.HUT.color) { on ->
                                    c.settings.updateSource { it.copy(mapHuts = on) }
                                }
                            }
                            add {
                                MapLayerToggle("WCs auf der Karte", ResortPlace.Kind.TOILET.icon, source.mapToilets, ResortPlace.Kind.TOILET.color) { on ->
                                    c.settings.updateSource { it.copy(mapToilets = on) }
                                }
                            }
                        }
                    }
                    if (plan && isOnPlan) add { MapControlButton(Icons.Filled.MyLocation, "Zu meinem Standort") { planCenter++ } }
                    add { SunButton(inMenu = true) }
                    if (!plan && (live.isRecording || finished.isNotEmpty())) add { MapControlButton(Icons.Filled.Route, "Skitag wählen") { trackMenu = true } }
                    if (live.isRecording) add { MapControlButton(Icons.Filled.PhotoCamera, "Foto zum Skitag") { menuOpen = false; takePhoto() } }
                    add {
                        MapControlButton(Icons.Filled.Fullscreen, "Vollbild") {
                            c.router.fullscreen = true; menuOpen = false
                        }
                    }
                })
                DropdownMenu(expanded = trackMenu, onDismissRequest = { trackMenu = false }) {
                    DropdownMenuItem(text = { Text("Kein Track") }, onClick = { hideTrack = true; trackMenu = false })
                    if (live.isRecording) {
                        DropdownMenuItem(text = { Text("Heute (live)") }, onClick = { hideTrack = false; selectedDayID = null; trackMenu = false })
                    }
                    for (d in finished.take(15)) {
                        DropdownMenuItem(text = { Text(Format.shortDay(d.startDate)) }, onClick = { hideTrack = false; selectedDayID = d.id; trackMenu = false })
                    }
                }
            }
        }

        if (navState.isActive) NavigationBanner(Modifier.padding(horizontal = Spacing.m))
        }

        // Zeitregler der Sonne und Tafel
        if (element == null) Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth()) {
        // Offenes Kartenmenü: Tafel klein und Zeitregler weg, damit das Menü nichts verdeckt. Danach ist beides wieder wie vorher.
        val small = minimized || menuOpen
        if (!menuOpen) SunTimePanel(Modifier.fillMaxWidth().padding(horizontal = Spacing.m))
        Surface(
            modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.m, vertical = Spacing.s)
                .pointerInput(Unit) {
                    var total = 0f
                    detectVerticalDragGestures(
                        onDragStart = { total = 0f },
                        onDragEnd = {
                            if (total > 40) { minimized = true; menuOpen = false }
                            if (total < -40) { minimized = false; menuOpen = false }
                        },
                    ) { _, dy -> total += dy }
                },
            shape = RoundedCornerShape(Radius.xl),
            color = Color.Transparent,
            shadowElevation = 6.dp,
        ) {
            Column(Modifier.background(AppColors.gradient(AppColors.cobaltSoft)).padding(Spacing.m).animateContentSize(), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                // Griff: Tippen klappt die Tafel ein.
                Box(Modifier.fillMaxWidth().height(14.dp).clickable { minimized = !small; menuOpen = false }, contentAlignment = Alignment.Center) {
                    Box(Modifier.size(width = 36.dp, height = 5.dp).clip(RoundedCornerShape(50)).background(AppColors.quiet.copy(alpha = 0.5f)))
                }
                if (small) {
                    MostUrgentNote(live, c.resortError)
                    if (live.isRecording && !finishing) CompactLive(live) { minimized = false; menuOpen = false } else Controls(live, expanded, { expanded = !expanded }, { confirmStop = true })
                } else {
                    val content: @Composable () -> Unit = {
                        Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                            Notes(live, source.walkingTest, c.resortError, showsAll = expanded)
                            if (live.isRecording && expanded && wayHomeNeedsLift) com.greg.skitracker.features.mountain.WayHomeRow()
                            when (live.state) {
                                TrackingSession.State.RECORDING -> {
                                    ActivityRow(live)
                                    GroupPicker(
                                        boardPage,
                                        listOf(BoardPage.LIVE to "Live", BoardPage.RUNS to "Fahrten", BoardPage.TECHNIQUE to "Technik"),
                                        { boardPage = it },
                                    )
                                    when (boardPage) {
                                        BoardPage.LIVE -> {
                                            LiveContent(live, c.defaultResort) { boardPage = BoardPage.RUNS }
                                            if (expanded) ExpandedContent(live)
                                        }
                                        BoardPage.RUNS -> RunsContent(live, c.defaultResort, selectedRun, { selectedRun = it })
                                        BoardPage.TECHNIQUE -> TechniqueContent(live, c.recordingPower(power).usesMotionSensors)
                                    }
                                }
                                else -> IdleContent(c.weather.isAvailable)
                            }
                        }
                    }
                    // Nie höher als der Platz: Dann lässt sich der Inhalt scrollen, und der Knopf darunter bleibt sichtbar.
                    val scroll = rememberScrollState()
                    Box(Modifier.heightIn(max = if (expanded) minOf(contentMax, 460.dp) else contentMax)
                        .verticalScroll(scroll, enabled = expanded || scroll.maxValue in 1 until Int.MAX_VALUE)) { content() }
                    Controls(live, expanded, { expanded = !expanded }, { confirmStop = true })
                }
            }
        }
        }
    }

    // Der Punkt aus dem Höhenprofil gehört zur Karte, nicht zum Pistenplan.
    com.greg.skitracker.features.map.ElementSheet(element, { element = null; profileMarker = null }) { profileMarker = it }

    if (confirmStop) {
        AlertDialog(
            onDismissRequest = { confirmStop = false },
            title = { Text("Skitag beenden?") },
            text = { Text("Die Aufzeichnung wird gestoppt und unter „Verlauf“ gespeichert.") },
            confirmButton = {
                TextButton(onClick = {
                    confirmStop = false
                    val id = c.store.activeDay()?.takeIf { it.mode == com.greg.skitracker.core.tracking.TrackingMode.SKI }?.id
                    c.finishDay { id?.let { nav.push(Screen.DayRecap(it)) } }
                }) { Text("Beenden und speichern", color = AppColors.danger) }
            },
            dismissButton = { TextButton(onClick = { confirmStop = false }) { Text("Abbrechen") } },
        )
    }
}

/** Blendet Status- und Navigationsleiste aus, solange das hier angezeigt wird; ein Wisch vom Rand zeigt sie kurz. */
@Composable
private fun HideSystemBars() {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(window) {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        bars.hide(WindowInsetsCompat.Type.systemBars())
        onDispose { bars.show(WindowInsetsCompat.Type.systemBars()) }
    }
}

fun selectionKey(sel: MapSelection): String = when (sel) {
    is MapSelection.PisteSelection -> sel.piste.groupKey
    is MapSelection.LiftSelection -> sel.lift.groupKey
}

/** Standort abgelehnt oder nur ungefähr (wie iOS 4.22). `null`: alles in Ordnung oder die App fragt beim Start selbst. */
private fun locationProblem(context: android.content.Context, isRecording: Boolean): String? {
    fun granted(p: String) = androidx.core.content.ContextCompat.checkSelfPermission(context, p) == android.content.pm.PackageManager.PERMISSION_GRANTED
    if (granted(android.Manifest.permission.ACCESS_FINE_LOCATION)) return null
    return when {
        granted(android.Manifest.permission.ACCESS_COARSE_LOCATION) -> "„Genauer Standort“ ist aus. Ohne ihn werden keine Abfahrten erkannt. Hier tippen zum Einschalten."
        isRecording -> "Der Standort ist abgeschaltet. Bis du ihn wieder erlaubst, wird nichts aufgezeichnet."
        else -> null
    }
}

/** So viele Hinweise stehen auf der normalen Tafel, sonst verdecken sie die Karte. */
private const val SHOWN_NOTES = 2

/** Die wichtigsten Hinweise, der Rest auf Antippen (hochgezogen immer alle). */
@Composable
private fun Notes(live: TrackingSession.Live, walkingSetting: Boolean, resortError: String?, showsAll: Boolean) {
    val all = urgentNotes(live, resortError, if (showsAll) null else 3600.0) + information(live, walkingSetting)
    var open by remember(showsAll) { mutableStateOf(false) }
    val shown = if (showsAll || open || all.size <= SHOWN_NOTES) all.size else SHOWN_NOTES
    for (note in all.take(shown)) note()
    val more = all.size - shown
    if (more > 0) {
        Box(Modifier.fillMaxWidth().heightIn(min = 40.dp).pressable { open = true }, contentAlignment = Alignment.Center) {
            Text(if (more == 1) "1 weiterer Hinweis" else "$more weitere Hinweise", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
        }
    }
}

/** Auf der kleinen Tafel höchstens einer: Wer sie klein lässt, darf trotzdem nichts Dringendes verpassen. */
@Composable
private fun MostUrgentNote(live: TrackingSession.Live, resortError: String?) {
    urgentNotes(live, resortError, 1800.0).firstOrNull()?.invoke()
}

/**
 * Hier muss man etwas tun, das Wichtigste zuerst: Menschen, Datenverlust, Heimweg, Akku.
 * [wayHomeWithin]: Heimweg zeigen, wenn der letzte Lift in höchstens so vielen Sekunden geht; null = gar nicht.
 */
@Composable
private fun urgentNotes(live: TrackingSession.Live, resortError: String?, wayHomeWithin: Double?): List<@Composable () -> Unit> {
    val context = LocalContext.current
    val c = context.container
    val wayHome by c.wayHome.state.collectAsState()
    val friendFalls = com.greg.skitracker.features.crew.friendFallNotes()
    val source by c.settings.source.collectAsState()
    val problem = if (source.replayFileName != null) null else locationProblem(context, live.isRecording)
    val notes = mutableListOf<@Composable () -> Unit>()

    notes += friendFalls
    problem?.let { text ->
        notes += {
            Box(Modifier.pressable {
                context.startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:${context.packageName}")))
            }) { Banner(text, AppColors.danger, Icons.Filled.Warning) }
        }
    }
    resortError?.let { notes += { Banner("Skigebiet konnte nicht geladen werden: $it", AppColors.danger, Icons.Filled.Warning) } }
    live.errorMessage?.let { notes += { Banner(it, AppColors.danger, Icons.Filled.Warning) } }
    if (live.isRecording && wayHomeWithin != null) {
        val left = wayHome.info?.takeIf { it.lift != null }?.remaining(System.currentTimeMillis() / 1000.0)
        if (wayHome.isStranded || (left != null && left <= wayHomeWithin)) notes += { com.greg.skitracker.features.mountain.WayHomeRow() }
    }
    live.batteryOutlook?.takeIf { live.isRecording && it.isTooShort }?.let { b ->
        val saving = c.recordingPower().activeProfile() == com.greg.skitracker.core.power.PowerProfile.BATTERY_SAVER || live.savingReason != null
        notes += {
            Banner("Der Akku reicht nur bis etwa ${Format.time(b.lastsUntil)}." + if (saving) "" else " Der Akku-Sparer in den Einstellungen hilft.",
                AppColors.warning, Icons.Filled.BatteryAlert)
        }
    }
    return notes
}

/** Auskünfte, bei denen gerade niemand etwas tun muss. */
@Composable
private fun information(live: TrackingSession.Live, walkingSetting: Boolean): List<@Composable () -> Unit> {
    val context = LocalContext.current
    val c = context.container
    val storage by c.storageWarning.collectAsState()
    val source by c.settings.source.collectAsState()
    val notes = mutableListOf<@Composable () -> Unit>()
    com.greg.skitracker.features.crew.meetingPointNote()?.let { notes += it }
    storage?.let { notes += { Banner(it, AppColors.warning, Icons.Filled.Warning) } }
    if (source.replayFileName == null && locationProblem(context, live.isRecording) == null && live.isRecording && live.lastAccuracy == null) {
        notes += { Banner("Suche GPS … Am besten kurz unter freiem Himmel warten.", AppColors.accentText, Icons.Filled.Info) }
    }
    live.poorReception?.let { accuracy ->
        notes += {
            Banner("GPS seit einigen Minuten nur auf ±${accuracy.roundToInt()} m genau. Trag das Handy weiter außen, nicht unter Rucksack oder Metall.",
                AppColors.warning, Icons.Filled.LocationOff)
        }
    }
    if (if (live.isRecording) live.mode == TrackingMode.WALKING_TEST else walkingSetting) {
        notes += { Banner("Testmodus Gehen ist an", AppColors.accent, Icons.Filled.DirectionsWalk) }
    }
    source.replayFileName?.takeIf { !live.isRecording }?.let { name ->
        notes += { Banner("Testmodus: Replay „$name“", AppColors.accent, Icons.Filled.Science) }
    }
    live.savingReason?.let { r ->
        notes += {
            Banner(
                when (r) {
                    is PowerSettings.AutoSave.Reason.LowBattery -> "Gespart wegen Akku unter ${r.percent} %"
                    PowerSettings.AutoSave.Reason.LowPowerMode -> "Gespart wegen Energiesparmodus"
                },
                AppColors.warning, Icons.Filled.BatteryAlert,
            )
        }
    }
    if (live.resumedAfterRestart && live.isRecording) notes += { Banner("Aufzeichnung nach Neustart fortgesetzt", AppColors.accent, Icons.Filled.Refresh) }
    val reason = live.autoStopReason
    if (reason != null && !live.isRecording) {
        notes += {
            Banner(
                if (reason == AutoStopRule.Reason.LEFT_RESORT) "Skitag automatisch beendet: Skigebiet verlassen"
                else "Skitag automatisch beendet: lange keine Bewegung",
                AppColors.textSecondary, Icons.Filled.Stop,
            )
        }
    }
    return notes
}

@Composable
private fun IdleContent(weatherAvailable: Boolean) {
    if (weatherAvailable) WeatherStrip()
    val friends = rememberFriendPins(onMountain = true)
    for (friend in friends.take(2)) FriendOnMountainRow(friend)
    if (friends.size > 2) {
        Text("und ${friends.size - 2} weitere am Berg", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
    }
    MaximumTodayToggle()
}

/** Ein Freund am Berg in einer Zeile. */
@Composable
private fun FriendOnMountainRow(pin: com.greg.skitracker.core.map.FriendPin) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        com.greg.skitracker.features.profile.RiderAvatar(pin.id, pin.initial, pin.color, 32.dp)
        Text(pin.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
        Text(pin.detail, Modifier.weight(1f), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary,
            maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
    }
}

/** Schnellschalter „Maximal für heute“: höchste Genauigkeit nur für diesen Tag, wirkt sofort. */
@Composable
fun MaximumTodayToggle() {
    val c = LocalContext.current.container
    val power by c.settings.power.collectAsState()
    val source by c.settings.source.collectAsState()
    val band = source.bandTest && c.usesBand   // der Band-Test zeichnet immer mit „Maximal“ auf
    val on = band || power.isMaximumForToday()
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.m)).background(if (on) AppColors.markerSoft else AppColors.surface).padding(horizontal = Spacing.m, vertical = Spacing.s),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        Icon(Icons.Filled.GpsFixed, null, tint = AppColors.ink, modifier = Modifier.size(18.dp))
        Column(Modifier.weight(1f)) {
            Text("Maximal für heute", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            val state = if (band) "Fest an, solange das Huawei Band als Sensor läuft" else if (on) null else "Profil „${power.profile.title}“"
            state?.let { Text(it, fontSize = 12.sp, color = AppColors.textSecondary) }
        }
        Switch(on, { v ->
            c.settings.updatePower { it.copy(maximumForDay = if (v) PowerSettings.nowSeconds() else null) }
            c.tracking.settingsChanged()
        }, enabled = !band, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.cobalt))
    }
}

enum class BoardPage { LIVE, RUNS, TECHNIQUE }

/** Was gerade passiert (Piste, Lift …) und wie lange der Tag schon läuft. */
@Composable
private fun ActivityRow(live: TrackingSession.Live) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Box(Modifier.size(10.dp).clip(RoundedCornerShape(50)).background(live.currentActivity?.color ?: AppColors.danger).border(1.5.dp, AppColors.outline, RoundedCornerShape(50)))
        Text(live.currentActivity?.activityTitle ?: "Aufzeichnung läuft", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
        val piste = live.currentPiste?.let { LocalContext.current.container.defaultResort?.pisteForGroup(it) }
        piste?.ref?.takeIf { it.isNotEmpty() }?.let { com.greg.skitracker.designsystem.PisteNumber(it, piste.difficulty) }
        Spacer(Modifier.weight(1f))
        Text(Format.timer(live.metrics.elapsed), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
    }
}

/** Fahrten-Seite der Tafel: Balken je Abfahrt (Farbe der Piste) und die Liste. */
@Composable
private fun RunsContent(live: TrackingSession.Live, resort: com.greg.skitracker.core.domain.Resort?, selected: Int?, onSelect: (Int?) -> Unit) {
    val runs = matchedRuns(live, resort)
    if (runs.isEmpty()) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Doodle(DoodleKind.SKIS, 48.dp, blob = AppColors.cobaltSoft)
            Text("Noch keine Abfahrt erkannt. Die erste erscheint hier als Balken.", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
    } else {
        // Ein Balken allein vergleicht nichts.
        if (runs.size > 1) InsetPanel { RunsBarChart(runs, resort, selected, onSelect) }
    }
    if (live.segments.isNotEmpty()) {
        InsetPanel {
            Text("Bisherige Fahrten", style = AppText.eyebrow, color = AppColors.textSecondary)
            Spacer(Modifier.height(Spacing.s))
            SegmentRows(live.segments, resort, null, limit = 30)
        }
    }
}

/** Abfahrten des Tages mit den Pisten der fertigen, je Startzeit (die laufende bleibt offen). */
@Composable
private fun matchedRuns(live: TrackingSession.Live, resort: com.greg.skitracker.core.domain.Resort?): List<com.greg.skitracker.core.tracking.Segment> {
    val tracking = LocalContext.current.container.tracking
    var runMatches by remember { mutableStateOf<Map<Double, com.greg.skitracker.core.tracking.DayAnalyzer.FinishedRun>>(emptyMap()) }
    // Auch wenn sich das Ende der letzten fertigen Abfahrt noch verschiebt (wie iOS 4.34)
    val finishedEnd = live.segments.dropLast(1).lastOrNull { it.kind == com.greg.skitracker.core.domain.SegmentKind.RUN }?.end
    LaunchedEffect(finishedEnd, resort) {
        if (resort != null) runMatches = tracking.matchFinishedRuns(runMatches, resort)
    }
    return live.summary.runs.map { run ->
        runMatches[run.start]?.takeIf { it.end == run.end }?.let { run.copy(matches = it.matches) } ?: run
    }
}

/** Die eben gefahrene Abfahrt: Piste und die Werte, die man im Lift wissen will. Antippen zeigt alle Fahrten (wie iOS 4.34). */
@Composable
private fun LastRunRow(runs: List<com.greg.skitracker.core.tracking.Segment>, resort: com.greg.skitracker.core.domain.Resort?, onOpen: () -> Unit) {
    val run = runs.lastOrNull() ?: return
    val piste = run.primaryKey?.let { resort?.titleForGroup(it) }
    Column(Modifier.fillMaxWidth().heightIn(min = 44.dp).pressable(onOpen), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Text("Abfahrt ${runs.size}", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            if (piste != null) Text(piste, Modifier.weight(1f, fill = false), fontSize = 14.sp, color = AppColors.textSecondary, maxLines = 1)
            Spacer(Modifier.weight(1f))
            if (com.greg.skitracker.core.analysis.RunAnnouncement.isFastest(runs))
                Text("🏆 Schnellste", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.ink,
                    modifier = Modifier.background(AppColors.gradient(AppColors.marker), RoundedCornerShape(50)).padding(horizontal = Spacing.s, vertical = 2.dp))
            Text("›", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
        }
        Text("${Format.speed(run.maxSpeed)} Spitze · ${Format.altitude(run.descent)} · ${Format.distance(run.distance)} · ${Format.duration(run.duration)}",
            fontSize = 14.sp, color = AppColors.textPrimary, maxLines = 1)
    }
}

/** Technik-Seite der Tafel. */
@Composable
private fun TechniqueContent(live: TrackingSession.Live, motion: Boolean) {
    if (live.technique.hasData || motion) {
        var now by remember { mutableStateOf(System.currentTimeMillis() / 1000.0) }
        LaunchedEffect(Unit) { while (true) { delay(1000); now = System.currentTimeMillis() / 1000.0 } }
        LiveTechniqueCard(live.technique, live.technique.lastPoint ?: now, live.liveBodyTurnRatio)
    } else {
        Banner("Technik live braucht die Bewegungssensoren (Einstellungen → Genauigkeit & Akku → Plan).", AppColors.accentText, Icons.Filled.Info)
    }
}

/** Im Lift: welcher es ist und wie lange es noch dauert (wie iOS 4.20). */
@Composable
private fun LiftProgressRow(status: com.greg.skitracker.core.tracking.LiftProgress.Status) {
    val resort = LocalContext.current.container.defaultResort
    val minutes = kotlin.math.ceil(status.remaining / 60).toInt()
    val time = if (status.remaining < 45) "gleich da" else "noch $minutes min"
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(resort?.titleForGroup(status.key) ?: "Lift", Modifier.weight(1f), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
            Text(if (status.endsAtMiddleStation) "$time bis zur Mittelstation" else time, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText, maxLines = 1)
        }
        Box(Modifier.fillMaxWidth().height(8.dp).background(AppColors.surface, RoundedCornerShape(4.dp))) {
            Box(Modifier.fillMaxWidth(status.fraction.toFloat().coerceIn(0.03f, 1f)).height(8.dp).background(AppColors.gradient(AppColors.cobalt), RoundedCornerShape(4.dp)))
        }
    }
}

@Composable
private fun LiveContent(live: TrackingSession.Live, resort: com.greg.skitracker.core.domain.Resort?, onOpenRuns: () -> Unit) {
    val m = live.metrics
    val summary = live.summary
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        // Im Lift, beim Anstehen und in der Pause ist Zeit zum Schauen
        val showsLastRun = live.currentActivity in listOf(com.greg.skitracker.core.domain.SegmentKind.LIFT,
            com.greg.skitracker.core.domain.SegmentKind.QUEUE, com.greg.skitracker.core.domain.SegmentKind.PAUSE) && summary.runs.isNotEmpty()
        live.liftStatus?.let {
            LiftProgressRow(it)
            // An der Mittelstation steigt kaum jemand aus.
            if (!it.endsAtMiddleStation) LiftExitsRow(it.key)
        }
        // Im Lift zählt die Abfahrt davor, nicht das Tempo der Gondel.
        if (showsLastRun) {
            val prompt by LocalContext.current.container.ratingPrompt.current.collectAsState()
            Column(Modifier.fillMaxWidth().background(AppColors.gradient(AppColors.surface), RoundedCornerShape(Radius.m)).padding(horizontal = Spacing.m, vertical = Spacing.xs)) {
                LastRunRow(matchedRuns(live, resort), resort, onOpenRuns)
                prompt?.let { com.greg.skitracker.features.ratings.RateRunRow(it.keys) }
            }
        } else SpeedReadout(m.currentSpeed, live.topSpeed, compact = false)
        // Die drei Tageswerte stehen weiß auf Gletscherblau.
        val white = AppColors.onAccent
        Row(Modifier.fillMaxWidth().background(AppColors.gradient(AppColors.cobalt), RoundedCornerShape(Radius.m)).padding(horizontal = Spacing.m, vertical = Spacing.s)) {
            Stat("Abfahrten", "${summary.runs.size}", Modifier.weight(1f), tint = white, labelColor = white)
            Stat("Bergab", Format.altitude(live.skiDescent), Modifier.weight(1f), tint = white, labelColor = white)
            if (showsLastRun) Stat("Höchsttempo", Format.speed(live.topSpeed), Modifier.weight(1f), tint = white, labelColor = white)
            else Stat("Strecke", Format.distance(m.distance), Modifier.weight(1f), tint = white, labelColor = white)
        }
        InsetPanel {
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Row {
                    Stat("Lifte", "${summary.lifts.size}", Modifier.weight(1f))
                    Stat("Bergauf", Format.altitude(m.ascent), Modifier.weight(1f))
                    Stat("Höhe", Format.altitude(m.currentAltitude), Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun ExpandedContent(live: TrackingSession.Live) {
    val m = live.metrics
    InsetPanel {
        Row {
            Stat("Ø in Bewegung", Format.speed(m.averageMovingSpeed), Modifier.weight(1f))
            Stat("In Bewegung", Format.hoursMinutes(m.movingTime), Modifier.weight(1f))
            live.batteryOutlook?.let { Stat("Akku reicht bis", "≈ ${Format.time(it.lastsUntil)}", Modifier.weight(1f)) }
        }
    }
    LiveMeasurementCard(live)
    MaximumTodayToggle()
    Text(
        "${powerTitle(live)} · Quelle: ${live.sourceName}",
        fontSize = 12.sp, color = AppColors.textTertiary,
    )
}

/** Messwerte der laufenden Aufnahme (wie `LiveMeasurementCard.swift`): wie gut das GPS gerade ist und was die
 *  Auswertung damit macht. */
@Composable
private fun LiveMeasurementCard(live: TrackingSession.Live) {
    val c = LocalContext.current.container
    val nav = navigator
    val snap = live.sensors
    val fix = snap.location
    val m = live.metrics
    fun rate(interval: Double?) = interval?.takeIf { it > 0 }?.let { String.format(java.util.Locale.GERMANY, "%.1f Hz", 1 / it) } ?: "–"
    InsetPanel {
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Text("Messung", style = AppText.eyebrow, color = AppColors.textSecondary)
            Row {
                Stat("GPS-Genauigkeit", fix?.let { "± ${it.horizontalAccuracy.roundToInt()} m" } ?: "–", Modifier.weight(1f))
                Stat("Letzter Punkt", snap.locationAge?.let { "vor ${it.toInt()} s" } ?: "–", Modifier.weight(1f))
                Stat("Rate", rate(snap.locationInterval), Modifier.weight(1f))
            }
            Row {
                Stat("Doppler", fix?.speed?.let { Format.speed(it) } ?: "–", Modifier.weight(1f))
                Stat("Höhe aus", when (m.altitudeSource) { com.greg.skitracker.core.tracking.AltitudeSource.GPS -> "GPS"; com.greg.skitracker.core.tracking.AltitudeSource.BAROMETER -> "Barometer"; null -> "–" }, Modifier.weight(1f))
                Stat("Verworfen", "${m.rejectedCount} · ${c.tracking.rejectedSpeedCount}", Modifier.weight(1f))
            }
            Text("Verworfen: Orte · Tempo-Sprünge", fontSize = 11.sp, color = AppColors.textTertiary)
            Text("Alle Sensoren live", Modifier.pressable { nav.push(com.greg.skitracker.app.Screen.SensorDebug) }.padding(vertical = Spacing.xs),
                fontSize = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
        }
    }
}

private fun powerTitle(live: TrackingSession.Live): String = when (live.powerState) {
    com.greg.skitracker.core.power.PowerPolicy.State.MOVING -> "In Bewegung: GPS genau"
    com.greg.skitracker.core.power.PowerPolicy.State.LIFT -> "Im Lift: GPS gedrosselt"
    com.greg.skitracker.core.power.PowerPolicy.State.STATIONARY -> "Pause: GPS minimal"
}

/** Welche Pisten oben losgehen, ohne die heute geschlossenen; mehr als sechs passen nicht in eine Zeile. */
@Composable
private fun LiftExitsRow(liftKey: String) {
    val c = LocalContext.current.container
    val all by c.navigation.exits.collectAsState()
    LaunchedEffect(Unit) { c.defaultResort?.let { c.navigation.prepare(it) } }
    val closed = c.navigation.closedGroups()
    val exits = all?.ofLift(liftKey).orEmpty().filter { it.key !in closed }.take(6)
    if (exits.isEmpty()) return
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        Text("Oben", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        for (e in exits) com.greg.skitracker.designsystem.PisteNumber(e.ref, e.difficulty)
    }
}

@Composable
private fun CompactLive(live: TrackingSession.Live, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = Spacing.xs),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        Box(Modifier.size(8.dp).clip(RoundedCornerShape(50)).background(live.currentActivity?.color ?: AppColors.danger))
        Text("${(live.metrics.currentSpeed * 3.6).roundToInt()}", style = MaterialTheme.typography.headlineMedium, color = AppColors.textPrimary)
        Text("km/h", color = AppColors.textSecondary)
        Spacer(Modifier.weight(1f))
        Text("${Format.runs(live.summary.runs.size)} · ${Format.altitude(live.skiDescent)}", color = AppColors.textSecondary, maxLines = 1)
    }
}

/** Steht statt der Knöpfe, solange gestartet oder ausgewertet wird. */
@Composable
private fun Busy(text: String) {
    Row(Modifier.fillMaxWidth().height(56.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        CircularProgressIndicator(Modifier.size(22.dp), color = AppColors.accent, strokeWidth = 2.dp)
        Spacer(Modifier.width(Spacing.s))
        Text(text, color = AppColors.textSecondary)
    }
}

@Composable
private fun Controls(live: TrackingSession.Live, expanded: Boolean, toggleExpanded: () -> Unit, stop: () -> Unit) {
    val context = LocalContext.current
    val finishing by context.container.isFinishing.collectAsState()
    if (finishing) return Busy("Wird ausgewertet …")
    when (live.state) {
        TrackingSession.State.IDLE -> Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalAlignment = Alignment.CenterVertically) {
            PrimaryButton("Skitag starten", Modifier.weight(1f), icon = Icons.Filled.PlayArrow) {
                (context as? MainActivity)?.requestStart() ?: context.container.startDay()
            }
            ToolsButton()
        }
        TrackingSession.State.STARTING -> Busy("Starte …")
        TrackingSession.State.RECORDING -> Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalAlignment = Alignment.CenterVertically) {
            RoundIconButton(if (expanded) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess, if (expanded) "Weniger anzeigen" else "Mehr anzeigen", toggleExpanded)
            SecondaryButton("Skitag beenden", Modifier.weight(1f), icon = Icons.Filled.Stop, tint = AppColors.danger, onClick = stop)
            ToolsButton()
        }
    }
}
