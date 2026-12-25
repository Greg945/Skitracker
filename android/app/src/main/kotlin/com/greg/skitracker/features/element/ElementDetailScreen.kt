package com.greg.skitracker.features.element

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material3.Icon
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
import androidx.compose.runtime.saveable.rememberSaveable
import com.greg.skitracker.core.sun.SunDay
import com.greg.skitracker.features.map.SunSection
import com.greg.skitracker.features.map.SunWindowsLabel
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.ElementStats
import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.crew.CrewRatings
import com.greg.skitracker.core.domain.ElementFacts
import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.map.MapHighlight
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.GroupPicker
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
import com.greg.skitracker.features.today.InsetPanel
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
        ScreenHeader(resort.shortTitleForGroup(groupKey), onBack = { nav.pop() })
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
    val rating = if (piste == null) null else rememberCrewRatings().summary(groupKey)
    var page by rememberSaveable { mutableStateOf(ElementPage.INFO) }
    val pages = listOfNotNull(ElementPage.INFO, ElementPage.RATINGS.takeIf { piste != null }, ElementPage.RIDES.takeIf { (stats?.count ?: 0) > 0 })
    // Wer beim Antippen einer anderen Piste auf „Fahrten“ stand, sieht dort nichts: dann die Infos.
    val shown = page.takeIf { it in pages } ?: ElementPage.INFO
    Column(
        modifier.verticalScroll(rememberScrollState()).padding(horizontal = Spacing.l, vertical = Spacing.s),
        verticalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        ElementHero(piste, lift, facts, stats, sunDay, rating)
        Actions(groupKey, isOverMap, onLeave)
        if (pages.size > 1) GroupPicker(shown, pages.map {
            it to when (it) { ElementPage.INFO -> if (isLift) "Der Lift" else "Die Piste"; ElementPage.RATINGS -> "Bewertungen"; ElementPage.RIDES -> "Deine Fahrten" }
        }, { page = it })
        when (shown) {
            ElementPage.INFO -> {
                map()
                TodayStateRow(groupKey)
                if (profiles.isNotEmpty()) PisteProfileSection(profiles, onMarker)
                // Ohne Fahrten stehen die Eckdaten der Piste schon im Kopf.
                if (isLift || (stats?.count ?: 0) > 0) FactsCard(lift, facts)
                Connections(groupKey)
                if (piste != null) {
                    sunDay?.let { SunSection(it) }
                    val video = remember(groupKey) { c.assets.videos(resort.id)?.video(piste.groupKey) }
                    if (video != null) PisteVideoCard(video)
                }
            }
            ElementPage.RATINGS -> piste?.let { PisteRatingSection(it) }
            ElementPage.RIDES -> stats?.let { YourRides(it) }
        }
        Spacer(Modifier.height(Spacing.xl))
    }
}

private enum class ElementPage { INFO, RATINGS, RIDES }

/** Kurz für die Titelzeile: „Piste 11“, „Lift B3“. Der ganze Name steht groß im Kopf darunter. */
fun Resort.shortTitleForGroup(groupKey: String): String {
    val ref = (if (groupKey.startsWith("lift:")) liftForGroup(groupKey)?.ref else pisteForGroup(groupKey)?.ref)?.takeIf { it.isNotEmpty() } ?: return titleForGroup(groupKey)
    return if (groupKey.startsWith("lift:")) "Lift $ref" else "Piste $ref"
}

/** Kopf: Nummer in Pistenfarbe, Name, Sterne, Sonne, ob schon gefahren, und deine wichtigsten Zahlen (oder die Eckdaten, solange du sie noch nicht gefahren bist). */
@Composable
private fun ElementHero(piste: Piste?, lift: Lift?, facts: ElementFacts, stats: ElementStats?, sunDay: SunDay?, rating: CrewRatings.Summary?) {
    val name = piste?.name?.takeIf { it.isNotEmpty() && it != piste.ref }
    val difficulty = piste?.difficulty?.title ?: ""
    // Ohne eigenen Namen steht die Schwierigkeit im Titel, die Nummer im Kreis daneben.
    val title = if (piste != null) name ?: difficulty.replaceFirstChar { it.uppercase() } else lift?.title ?: ""
    val subtitle = when {
        piste == null -> lift?.kind?.title
        name == null -> if (piste.isConnection) "Verbindung" else null
        else -> (if (piste.isConnection) "Verbindung" else "Piste") + " · $difficulty"
    }
    AppCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            val color = piste?.difficulty?.color ?: AppColors.ink
            Box(Modifier.size(52.dp).background(color, CircleShape).border(1.5.dp, AppColors.outline, CircleShape), contentAlignment = Alignment.Center) {
                val ref = piste?.ref ?: lift?.ref
                if (lift != null && ref.isNullOrEmpty()) Icon(Icons.Filled.Tram, null, tint = AppColors.marker)
                else Text(ref ?: "–", fontSize = if ((ref?.length ?: 0) > 2) 15.sp else 19.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1,
                    color = if (piste != null) AppColors.onFill(color) else AppColors.marker)
            }
            Column(Modifier.weight(1f)) {
                subtitle?.let { Text(it, fontSize = 15.sp, color = AppColors.textSecondary) }
                Text(title, style = AppText.title, color = AppColors.textPrimary, maxLines = 3)
            }
        }
        rating?.let { r ->
            Row(Modifier.padding(top = Spacing.m), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                StarsView(r.average)
                Text("${RatingText.average(r.average)} · ${RatingText.count(r.count)}", fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
        }
        sunDay?.let { Box(Modifier.padding(top = Spacing.m)) { SunWindowsLabel(it) } }
        if (stats == null) return@AppCard
        val driven = stats.count > 0
        Row(Modifier.padding(vertical = Spacing.m), horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            if (driven) {
                Text("${stats.count}× gefahren", fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text(if (stats.dayCount == 1) "an 1 Tag" else "an ${stats.dayCount} Tagen", fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
            } else Text("Noch nicht gefahren", fontWeight = FontWeight.Bold, color = AppColors.textSecondary)
        }
        val length = if (facts.length > 0) Format.distance(facts.length) else "–"
        InsetPanel {
            StatGrid(
                when {
                    !driven -> listOf(
                        "Länge" to length, "Höhenmeter" to Format.altitude(facts.drop),
                        "Fahrzeit" to ((if (lift != null) facts.duration?.let { Format.duration(it) } else facts.estimatedRunTime?.let { runTime(it) }) ?: "–"),
                    )
                    stats.isLift -> listOf(
                        "Ø Warten" to (stats.averageWait?.let { Format.duration(it) } ?: "–"),
                        "Ø Fahrt" to (stats.averageRideTime?.let { Format.duration(it) } ?: "–"),
                        "Bergauf" to Format.altitude(stats.totalAscent),
                    )
                    else -> listOf(
                        "Bestzeit" to (stats.fastestTime?.let { Format.duration(it.duration) } ?: "–"),
                        "Max" to (stats.topSpeed?.let { Format.speed(it.maxSpeed) } ?: "–"),
                        "Länge" to length,
                    )
                },
                columns = 3,
            )
        }
    }
}

/** Geschätzte Fahrzeit, auf Minuten gerundet: Genauer wäre geraten. */
private fun runTime(seconds: Double) = "ca. " + Format.hoursMinutes(seconds.coerceAtLeast(60.0))

/** „Zahlen“ aus dem Skigebiets-Paket. */
@Composable
private fun FactsCard(lift: Lift?, facts: ElementFacts) = AppCard {
    SectionTitle("Zahlen")
    StatGrid(
        if (lift != null) listOfNotNull(
            facts.duration?.let { "Fahrzeit laut Plan" to Format.duration(it) },
            facts.speed?.let { "Tempo" to Format.speed(it) },
            "Länge" to Format.distance(facts.length),
            facts.bottom?.let { "Talstation" to Format.altitude(it) },
            facts.top?.let { "Bergstation" to Format.altitude(it) },
            facts.drop?.let { "Höhenunterschied" to Format.altitude(it) },
            facts.capacity?.let { "Kapazität" to "${it.toInt()} P./h" },
        ) else listOfNotNull(
            if (facts.length > 0) "Länge" to Format.distance(facts.length) else null,
            facts.estimatedRunTime?.let { "Fahrzeit" to runTime(it) },
            facts.drop?.let { "Höhenunterschied" to Format.altitude(it) },
            facts.gradient?.let { "Ø Gefälle" to "${it.roundToInt()} %" },
        ),
        columns = 2,
    )
    if (lift != null) listOfNotNull("Sitzheizung".takeIf { lift.heated == true }, "Wetterschutzhaube".takeIf { lift.bubble == true }).takeIf { it.isNotEmpty() }?.let {
        Text("Ausstattung: " + it.joinToString(" · "), Modifier.padding(top = Spacing.s), style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
    }
}

/** Nur, was weder im Kopf (Bestzeit, Höchsttempo) noch in der Liste darunter steht. */
@Composable
private fun YourRides(s: ElementStats) {
    val nav = navigator
    AppCard {
        StatGrid(
            if (s.isLift) listOfNotNull(
                s.longestWait?.takeIf { it > 0 }?.let { "Längste Wartezeit" to Format.duration(it) },
                s.firstRide?.let { "Erste Fahrt" to Format.shortDay(it.start) },
            ) else listOfNotNull(
                s.averageTime?.let { "Ø Zeit" to Format.duration(it) },
                s.fastestAverage?.let { "Bestes Ø-Tempo" to Format.speed(it.averageSpeed) },
                "Strecke insgesamt" to Format.distance(s.totalDistance),
                s.firstRide?.let { "Erste Fahrt" to Format.shortDay(it.start) },
            ),
            columns = 2,
        )
    }
    AppCard {
        SectionTitle("Alle Fahrten")
        for (ride in s.rides.take(RIDE_LIMIT)) {
            Row(
                Modifier.fillMaxWidth().clickable { nav.push(Screen.DayDetail(ride.dayID)) }.padding(vertical = Spacing.xs),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text("${Format.shortDay(ride.start)}, ${Format.time(ride.start)}" + if (!s.isLift && ride == s.fastestTime) " · 👑 Bestzeit" else "", color = AppColors.textPrimary)
                    Text(
                        Format.duration(ride.duration) + (ride.wait?.let { " · ${Format.duration(it)} gewartet" } ?: ""),
                        style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
                    )
                }
                if (!s.isLift) Text(Format.speed(ride.maxSpeed), fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                Spacer(Modifier.width(Spacing.xs))
            }
        }
        if (s.count > RIDE_LIMIT) Text("Die letzten $RIDE_LIMIT von ${s.count} Fahrten.", style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary)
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
