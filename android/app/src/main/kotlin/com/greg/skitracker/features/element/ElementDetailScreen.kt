package com.greg.skitracker.features.element

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import com.greg.skitracker.core.sun.SunDay
import com.greg.skitracker.features.map.SunSection
import com.greg.skitracker.features.map.SunWindowsLabel
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.ElementStats
import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.map.MapHighlight
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Dot
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PisteNumber
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatGrid
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.features.map.ResortMap
import com.greg.skitracker.features.map.rememberMyLocation
import com.greg.skitracker.features.history.rememberSeasonTotals
import com.greg.skitracker.features.today.selectionKey
import com.greg.skitracker.features.ratings.PisteRatingSection
import com.greg.skitracker.features.ratings.RatingText
import com.greg.skitracker.features.ratings.StarsView
import com.greg.skitracker.features.ratings.rememberCrewRatings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** Piste oder Lift als ganzer Bildschirm, aus Listen geöffnet, mit eigener kleiner Karte. */
@Composable
fun ElementDetailScreen(groupKey: String) {
    val nav = navigator
    val resort = LocalContext.current.container.defaultResort ?: return
    var marker by remember { mutableStateOf<GeoPoint?>(null) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(resort.titleForGroup(groupKey), onBack = { nav.pop() })
        ElementDetailContent(groupKey, Modifier.fillMaxSize(), onMarker = { marker = it }) {
            // Karte mit der Linie hervorgehoben
            val line = remember(groupKey) { MapHighlight.of(groupKey, resort)?.lines?.flatten().orEmpty() }
            if (line.size >= 2) {
                Box(Modifier.fillMaxWidth().height(240.dp).clip(RoundedCornerShape(Radius.l))) {
                    val pts = line.mapIndexed { i, g -> com.greg.skitracker.core.tracking.TrackPoint(i.toDouble(), g, 0.0, 0.0, 5.0) }
                    ResortMap(
                        resort, Modifier.fillMaxSize(), embedded = true, fitToTrack = true, marker = marker,
                        track = MapTrack(pts, emptyList(), revision = groupKey.hashCode()),
                        onSelect = { sel -> if (selectionKey(sel) != groupKey) nav.push(Screen.Element(selectionKey(sel))) },
                    )
                }
            }
        }
    }
}

/**
 * Daten aus dem Skigebiets-Paket und deine Fahrten darauf (wie `ElementDetailSheet.swift`). [map]: Platz für eine Karte;
 * im Blatt über der Karte bleibt er leer. [onMarker] meldet die im Höhenprofil gewählte Stelle.
 */
@Composable
fun ElementDetailContent(
    groupKey: String,
    modifier: Modifier = Modifier,
    /** Liegt schon über der Karte, auf der die Piste markiert ist. */
    isOverMap: Boolean = false,
    /** Läuft, bevor es zur Karte geht (z. B. das Blatt schließen). */
    onLeave: () -> Unit = {},
    onMarker: (GeoPoint?) -> Unit = {},
    map: @Composable () -> Unit = {},
) {
    val c = LocalContext.current.container
    val nav = navigator
    val resort = c.defaultResort ?: return
    val isLift = groupKey.startsWith("lift:")
    val piste = if (isLift) null else resort.pisteForGroup(groupKey)
    val lift = if (isLift) resort.liftForGroup(groupKey) else null
    val facts = if (isLift) resort.factsForLiftGroup(groupKey) else resort.factsForPisteGroup(groupKey)
    val totals = rememberSeasonTotals()
    val stats by produceState<ElementStats?>(null, totals) {
        value = totals?.let { t -> withContext(Dispatchers.Default) { ElementStats(groupKey, t.inputs) } }
    }
    // Sonnenzeiten der Piste heute (nur Pisten)
    val sunDay by produceState<SunDay?>(null, groupKey) { value = piste?.let { c.sun.today(it.groupKey) } }
    // Höhenprofile der Piste; leer bei Liften und kurzen Verbindungsstummeln
    val profiles by produceState<List<PisteProfile>>(emptyList(), groupKey) {
        value = emptyList()
        if (isLift) return@produceState
        val ways = resort.pistes.filter { it.groupKey == groupKey }
        value = withContext(Dispatchers.Default) { PisteProfile.all(ways, c.terrain(resort.id)) }
    }
    Column(
        modifier.verticalScroll(rememberScrollState()).padding(horizontal = Spacing.l, vertical = Spacing.s),
        verticalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Dot(piste?.difficulty?.color ?: AppColors.lift)
            Text(piste?.difficulty?.title ?: lift?.kind?.title ?: "", color = AppColors.textSecondary)
        }
        if (piste != null) rememberCrewRatings().summary(groupKey)?.let { r ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                StarsView(r.average)
                Text("${RatingText.average(r.average)} · ${RatingText.count(r.count)}", fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
        }
        Actions(groupKey, isOverMap, onLeave)
        if (piste != null) {
            sunDay?.let { SunWindowsLabel(it) }
            val video = remember(groupKey) { c.assets.videos(resort.id)?.video(piste.groupKey) }
            if (video != null) PisteVideoCard(video)
            sunDay?.let { SunSection(it) }
        }
        map()
        TodayStateRow(groupKey)
        if (piste != null) PisteRatingSection(piste)
        AppCard {
            SectionTitle(if (isLift) "Lift" else "Piste")
            StatGrid(
                if (isLift) listOfNotNull(
                    "Länge" to Format.distance(facts.length),
                    facts.bottom?.let { "Tal" to Format.altitude(it) },
                    facts.top?.let { "Berg" to Format.altitude(it) },
                    facts.drop?.let { "Höhenunterschied" to Format.altitude(it) },
                    facts.gradient?.let { "Ø Steigung" to "${it.roundToInt()} %" },
                    facts.duration?.let { "Fahrzeit" to Format.duration(it) },
                    facts.speed?.let { "Tempo" to Format.speed(it) },
                    facts.capacity?.let { "Kapazität" to "${it.toInt()} P./h" },
                    if (facts.sections > 1) "Sektionen" to "${facts.sections}" else null,
                ) else listOfNotNull(
                    "Länge" to Format.distance(facts.length),
                    facts.estimatedRunTime?.let { "Fahrzeit" to "ca. ${Format.duration(it)}" },
                    facts.top?.let { "Start" to Format.altitude(it) },
                    facts.bottom?.let { "Ziel" to Format.altitude(it) },
                    facts.drop?.let { "Höhenunterschied" to Format.altitude(it) },
                    facts.gradient?.let { "Ø Gefälle" to "${it.roundToInt()} %" },
                    if (facts.sections > 1) "Abschnitte" to "${facts.sections}" else null,
                ),
                columns = 3,
            )
        }
        if (profiles.isNotEmpty()) PisteProfileSection(profiles, onMarker)
        Connections(groupKey)
        val s = stats
        if (s != null && s.count > 0) {
            AppCard {
                SectionTitle("Deine Fahrten") { Text("${s.count}× an ${s.dayCount} Tagen", color = AppColors.textSecondary) }
                StatGrid(
                    if (isLift) listOfNotNull(
                        s.averageWait?.let { "Ø Wartezeit" to Format.duration(it) },
                        s.longestWait?.takeIf { it > 0 }?.let { "Längste Wartezeit" to Format.duration(it) },
                        s.averageRideTime?.let { "Ø Fahrzeit" to Format.duration(it) },
                        "Bergauf" to Format.altitude(s.totalAscent),
                    ) else listOfNotNull(
                        s.topSpeed?.let { "Höchsttempo" to Format.speed(it.maxSpeed) },
                        s.fastestAverage?.let { "Bestes Ø" to Format.speed(it.averageSpeed) },
                        s.fastestTime?.let { "Bestzeit" to Format.duration(it.duration) },
                        s.averageTime?.let { "Ø Zeit" to Format.duration(it) },
                        "Strecke" to Format.distance(s.totalDistance),
                    ),
                    columns = 2,
                )
                for (ride in s.rides.take(RIDE_LIMIT)) {
                    Row(
                        Modifier.fillMaxWidth().clickable { nav.push(Screen.DayDetail(ride.dayID)) }.padding(vertical = Spacing.xs),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text("${Format.shortDay(ride.start)}, ${Format.time(ride.start)}", color = AppColors.textPrimary)
                            Text(
                                Format.duration(ride.duration) + (ride.wait?.let { " · ${Format.duration(it)} gewartet" } ?: ""),
                                style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
                            )
                        }
                        if (!isLift) Text(Format.speed(ride.maxSpeed), fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                        Spacer(Modifier.width(Spacing.xs))
                    }
                }
                if (s.count > RIDE_LIMIT) Text("Die letzten $RIDE_LIMIT von ${s.count} Fahrten.", style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary)
            }
        } else if (s != null) {
            Text(if (isLift) "Mit diesem Lift bist du noch nicht gefahren." else "Diese Piste bist du noch nicht gefahren.", color = AppColors.textSecondary)
        }
        Spacer(Modifier.height(Spacing.xl))
    }
}

private const val RIDE_LIMIT = 20

/** Wie es weitergeht: beim Lift die Pisten ab der Bergstation, bei der Piste die Lifte, die zu ihr führen. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Connections(groupKey: String) {
    val c = LocalContext.current.container
    val resort = c.defaultResort ?: return
    val all by c.navigation.exits.collectAsState()
    LaunchedEffect(Unit) { c.navigation.prepare(resort) }
    val closed = c.navigation.closedGroups()
    if (groupKey.startsWith("lift:")) {
        val exits = all?.ofLift(groupKey).orEmpty()
        if (exits.isNotEmpty()) AppCard {
            SectionTitle("Pisten ab der Bergstation")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                for (e in exits) PisteNumber(e.ref, e.difficulty, isClosed = e.key in closed)
            }
        }
    } else {
        val lifts = all?.liftsTo(groupKey).orEmpty().filter { resort.liftForGroup(it)?.kind != LiftKind.MAGIC_CARPET }
        if (lifts.isNotEmpty()) AppCard {
            SectionTitle("Lifte zu dieser Piste")
            for (key in lifts.take(4)) Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Text(resort.titleForGroup(key), Modifier.weight(1f), color = AppColors.textPrimary)
                if (key in closed) Text("heute zu", fontWeight = FontWeight.SemiBold, color = AppColors.danger)
            }
        }
    }
}

/** Zur Karte und zur Navi. Hinführen nur, wo es geht: im Skigebiet. */
@Composable
private fun Actions(groupKey: String, isOverMap: Boolean, onLeave: () -> Unit) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val resort = c.defaultResort ?: return
    val me = rememberMyLocation(context)?.takeIf { resort.manifest.contains(it) }
    val scope = rememberCoroutineScope()
    var planning by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    if (me == null && isOverMap) return
    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        if (me != null) SecondaryButton(if (planning) "Plane …" else "Hinführen", Modifier.weight(1f), Icons.Filled.Navigation) {
            if (planning) return@SecondaryButton
            planning = true; problem = null
            scope.launch {
                val ok = c.navigation.navigate(NavigationService.Goal.Group(groupKey), me, resort)
                planning = false
                if (ok) {
                    onLeave(); nav.popTo { false }; c.router.tab = AppTab.Today
                } else problem = "Kein Weg gefunden, der offen ist und zu deinem Können passt."
            }
        }
        if (!isOverMap) SecondaryButton("Auf der Karte", Modifier.weight(1f), Icons.Filled.Map) {
            onLeave(); nav.popTo { false }; c.router.showOnMap(groupKey)
        }
    }
    problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary) }
}

/** „Heute offen“ bzw. „Heute geschlossen“ mit Betriebszeit, nur mit frischem Stand. */
@Composable
private fun TodayStateRow(groupKey: String) {
    val c = LocalContext.current.container
    val status by c.resortStatus.status.collectAsState()
    LaunchedEffect(Unit) { c.resortStatus.refresh() }
    val s = status?.takeIf { it.isFresh(System.currentTimeMillis() / 1000.0) } ?: return
    val state = s.state(groupKey) ?: return
    val hours = s.lifts[groupKey]?.hours
    val text = when (state) {
        com.greg.skitracker.core.status.ResortStatus.State.OPEN -> "Heute offen" + (hours?.let { " · ${com.greg.skitracker.features.mountain.StatusText.clock(it.opens)}–${com.greg.skitracker.features.mountain.StatusText.clock(it.closes)}" } ?: "")
        com.greg.skitracker.core.status.ResortStatus.State.CLOSED -> "Heute geschlossen"
        com.greg.skitracker.core.status.ResortStatus.State.PARTLY -> "Heute teilweise offen"
    }
    val color = if (state == com.greg.skitracker.core.status.ResortStatus.State.CLOSED) AppColors.danger else AppColors.success
    com.greg.skitracker.designsystem.Banner("$text (${com.greg.skitracker.features.mountain.StatusText.asOf(s.asOf)}, ischgl.com)", color)
}
