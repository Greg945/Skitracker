package com.greg.skitracker.features.history

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.CallMade
import androidx.compose.material.icons.automirrored.filled.TrendingUp
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.ArrowOutward
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.Height
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SouthEast
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.HistoryPage
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.DayRelief
import com.greg.skitracker.core.analysis.MonthGroup
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.analysis.SeasonFilter
import com.greg.skitracker.core.analysis.SkiSeason
import com.greg.skitracker.core.analysis.TechniqueTotals
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.store.SeasonTotals
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.DayReliefView
import com.greg.skitracker.designsystem.Doodle
import com.greg.skitracker.designsystem.DoodleEmptyState
import com.greg.skitracker.designsystem.DoodleKind
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.MiniChart
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.SketchNote
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.TabHeader
import com.greg.skitracker.designsystem.TabOption
import com.greg.skitracker.designsystem.TileGrid
import com.greg.skitracker.designsystem.pressable
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Aus den Skitagen berechneter Wert, im Hintergrund gerechnet und in `dayValues` gemerkt: Beim nächsten Öffnen ist er sofort da.
 * [days]: genau die Tage, aus denen er entsteht. Ändert sich einer, wird neu gerechnet.
 */
@Composable
private fun <T : Any> rememberDayValue(name: Any, days: List<DayRecord>, compute: () -> T): T? {
    val c = LocalContext.current.container
    val value by produceState<T?>(c.dayValues.get(name, days), name, days) {
        value = c.dayValues.get<T>(name, days) ?: withContext(Dispatchers.Default) {
            compute().also { new ->
                // Hat sich inzwischen ein Tag geändert, passt der Wert nicht sicher zu `days`.
                if (days.all { c.store.day(it.id) == it }) c.dayValues.put(name, days, new)
            }
        }
    }
    return value
}

/** Summen, Rekorde und Pisten-Sammlung, neu berechnet, sobald sich die Skitage ändern. */
@Composable
fun rememberSeasonTotals(filter: SeasonFilter = SeasonFilter.All): SeasonTotals? {
    val c = LocalContext.current.container
    val days by c.store.days.collectAsState()
    val finished = days.filter { !it.isActive }
    return rememberDayValue("totals" to filter, finished) {
        val seasons = SkiSeason.all(finished.map { it.startDate })
        SeasonTotals.compute(c.store, c.defaultResort) { filter.includes(it.startDate, seasons) }
    }
}

/** Technik über alle Skitage (liest die Trackpunkte, im Hintergrund). */
@Composable
fun rememberTechniqueTotals(filter: SeasonFilter = SeasonFilter.All): TechniqueTotals? {
    val c = LocalContext.current.container
    val days by c.store.days.collectAsState()
    val all = days.filter { !it.isActive }
    val seasons = SkiSeason.all(all.map { it.startDate })
    val finished = all.filter { filter.includes(it.startDate, seasons) }
    return rememberDayValue("technique" to filter, finished) { TechniqueTotals.compute(c.store, finished) }
}

/** Reliefs je Tag (grob aus den Abschnitten) für Liste und Kopf. */
@Composable
private fun rememberReliefs(days: List<DayRecord>): Map<String, List<DayRelief.Sample>> {
    val c = LocalContext.current.container
    return rememberDayValue("reliefs", days) { days.associate { it.id to DayRelief.samples(c.store.segments(it)) } }.orEmpty()
}

fun seasonTitle(days: List<DayRecord>, filter: SeasonFilter): String {
    val seasons = SkiSeason.all(days.map { it.startDate })
    if (seasons.isEmpty()) return "Deine Saison"
    return filter.resolve(seasons)?.let { "Winter ${it.name}" } ?: "Alle Winter"
}

/** Auswahl des Winters; nur da, wenn es mehr als einen gibt. */
@Composable
fun SeasonPicker(days: List<DayRecord>) {
    val router = LocalContext.current.container.router
    val seasons = SkiSeason.all(days.map { it.startDate })
    if (seasons.size < 2) return
    val current: SkiSeason? = router.seasonFilter.resolve(seasons)
    val options = seasons.map { it as SkiSeason? to it.name } + (null to "Alle Winter")
    GroupPicker(current, options, { router.seasonFilter = if (it == null) SeasonFilter.All else SeasonFilter.Season(it) })
}


/**
 * Verlauf (früher „Saison“, wie `HistoryView.swift`): alle Skitage in vier Unter-Tabs. Tage (Saison-Gebirge und
 * Liste), Rekorde (Bestwert-Sticker und Lifttickets), Trends (Werte über die Tage mit Trendlinie), Sprünge.
 */
@Composable
fun HistoryScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val router = c.router
    val all by c.store.days.collectAsState()
    val finished = all.filter { !it.isActive }
    val seasons = SkiSeason.all(finished.map { it.startDate })
    val days = finished.filter { router.seasonFilter.includes(it.startDate, seasons) }
    val totals = rememberSeasonTotals(router.seasonFilter)
    val technique = rememberTechniqueTotals(router.seasonFilter)
    val everything = rememberSeasonTotals()
    val allTechnique = rememberTechniqueTotals()
    var pendingDelete by remember { mutableStateOf<DayRecord?>(null) }
    var bestPart by rememberSaveable { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize()) {
        TabHeader(
            "Verlauf", router.historyPage,
            listOf(
                TabOption(HistoryPage.DAYS, "Tage", Icons.Filled.CalendarMonth),
                TabOption(HistoryPage.BEST, "Bestwerte", Icons.Filled.EmojiEvents),
            ),
            { router.historyPage = it }, subtitle = seasonTitle(finished, router.seasonFilter), doodle = router.historyPage.doodle,
        ) { RoundIconButton(Icons.Filled.Settings, "Einstellungen", { nav.push(Screen.Settings) }, size = 40.dp) }
        if (days.isEmpty()) {
            PageScroll {
                DoodleEmptyState(
                    DoodleKind.SQUIGGLE, "Noch keine Skitage",
                    "Starte unter „Heute“ deinen ersten Skitag. Danach siehst du hier jeden Tag, deine Summen, Rekorde und Trends.",
                )
            }
            return@Column
        }
        when (router.historyPage) {
            HistoryPage.DAYS -> DaysPage(days, totals, finished) { pendingDelete = it }
            HistoryPage.BEST -> {
                GroupPicker(bestPart, listOf(0 to "Rekorde", 1 to "Trends", 2 to "Sprünge", 3 to "Abzeichen"), { bestPart = it },
                    Modifier.padding(horizontal = Spacing.l, vertical = Spacing.xs))
                when (bestPart) {
                    0 -> RecordsPage(totals, technique)
                    1 -> TrendsPage(technique)
                    2 -> JumpsPage(technique)
                    else -> com.greg.skitracker.features.profile.BadgesPage(everything, allTechnique)
                }
            }
        }
    }
    pendingDelete?.let { day ->
        AlertDialog(
            onDismissRequest = { pendingDelete = null },
            title = { Text("Skitag löschen?") },
            text = { Text("Alle Fahrten und Trackpunkte dieses Tages werden gelöscht. Das lässt sich nicht rückgängig machen (außer über ein Backup).") },
            confirmButton = { TextButton({ c.store.delete(day); pendingDelete = null }) { Text("Löschen", color = AppColors.danger) } },
            dismissButton = { TextButton({ pendingDelete = null }) { Text("Abbrechen") } },
        )
    }
}

// MARK: Tage

@Composable
private fun DaysPage(days: List<DayRecord>, totals: SeasonTotals?, allDays: List<DayRecord>, onDelete: (DayRecord) -> Unit) {
    val nav = navigator
    val reliefs = rememberReliefs(days)
    PageScroll(spacing = Spacing.m) {
        SeasonPicker(allDays)
        SeasonHeader(totals, days, reliefs)
        val trips = skiTrips(days)
        if (trips.isNotEmpty()) {
            Text("Urlaube", style = AppText.eyebrow, color = AppColors.textPrimary, modifier = Modifier.padding(top = Spacing.s))
            for (trip in trips) TripRow(trip, days.filter { it.id in trip.dayIDs }) { nav.push(Screen.Trip(trip.id)) }
        }
        val months = remember(days) { MonthGroup.groups(days) { it.startDate } }
        for (month in months) {
            Row(Modifier.padding(top = Spacing.s), verticalAlignment = Alignment.Bottom) {
                Text(if (months.size == 1) "Alle Skitage" else DateTimeFormatter.ofPattern("MMMM yyyy", deAT).format(month.month),
                    Modifier.weight(1f), style = AppText.eyebrow, color = AppColors.textPrimary)
                // Bei nur einem Monat steht die Summe schon ganz oben. Testtage zählen nicht zu den Höhenmetern.
                if (months.size > 1) Text(
                    (if (month.items.size == 1) "1 Skitag" else "${month.items.size} Skitage") + " · " +
                        Format.altitude(month.items.sumOf { if (it.mode == TrackingMode.SKI) it.descent else 0.0 }),
                    fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary,
                )
            }
            for (day in month.items) DayRow(day, reliefs[day.id].orEmpty(), { nav.push(Screen.DayDetail(day.id)) }) { onDelete(day) }
        }
        Text("Lange drücken, um einen Tag zu löschen.", fontSize = 12.sp, color = AppColors.textTertiary)
    }
}

/** Die Saison als Gebirge: die Reliefs der letzten Tage hintereinander, davor die Summen. */
@Composable
private fun SeasonHeader(totals: SeasonTotals?, days: List<DayRecord>, reliefs: Map<String, List<DayRelief.Sample>>) {
    AppCard(fill = AppColors.violet) {
        Box(Modifier.fillMaxWidth()) {
            val recent = days.take(6).mapNotNull { reliefs[it.id] }.filter { it.size > 1 }
            Box(Modifier.fillMaxWidth().height(70.dp)) {
                recent.withIndex().reversed().forEach { (i, samples) ->
                    DayReliefView(
                        samples, Modifier.fillMaxSize().padding(top = (i * 4).dp),
                        lineWidth = if (i == 0) 2.5.dp else 1.2.dp, filled = i == 0, alpha = if (i == 0) 1f else 0.4f - i * 0.05f, onRed = true,
                    )
                }
            }
        }
        Column {
            BigNumber(formatted = Format.altitude(totals?.descent ?: 0.0), style = AppText.hero, color = AppColors.onAccent, unitColor = AppColors.onAccent)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("bergab diese Saison", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.onAccent)
                StickerChip(totals?.let { if (it.days == 1) "1 Skitag" else "${it.days} Skitage" } ?: "–", Icons.Filled.AcUnit)
            }
        }
        TileGrid(
            3,
            listOf(
                { m -> StatTile("Abfahrten", "${totals?.runs ?: 0}", m, icon = Icons.Filled.DownhillSkiing, chart = MiniChart.Dots(minOf(totals?.runs ?: 0, 14), 14)) },
                { m -> StatTile("Lifte", "${totals?.lifts ?: 0}", m, icon = Icons.Filled.Landscape) },
                { m -> StatTile("Strecke", Format.distance(totals?.distance ?: 0.0), m, icon = Icons.Filled.Straighten) },
            ),
            tinted = false,
        )
    }
}

private val deAT = Locale.forLanguageTag("de-AT")

private fun zoned(t: Double) = Instant.ofEpochMilli((t * 1000).toLong()).atZone(ZoneId.systemDefault())

fun shortDate(t: Double): String = DateTimeFormatter.ofPattern("d. MMM", deAT).format(zoned(t))

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun DayRow(day: DayRecord, relief: List<DayRelief.Sample>, onClick: () -> Unit, onLongClick: () -> Unit) {
    val d = zoned(day.startDate)
    val shape = RoundedCornerShape(Radius.m)
    Row(
        Modifier.fillMaxWidth().background(AppColors.surface, shape).border(1.5.dp, AppColors.stroke, shape)
            .combinedClickable(onClick = onClick, onLongClick = onLongClick).padding(Spacing.m),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Column(
            Modifier.size(52.dp).background(AppColors.gradient(AppColors.cobalt), RoundedCornerShape(Radius.s)).border(1.5.dp, AppColors.outline, RoundedCornerShape(Radius.s)),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
        ) {
            Text("${d.dayOfMonth}", fontSize = 22.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.onAccent, lineHeight = 22.sp)
            Text(d.month.getDisplayName(TextStyle.SHORT, deAT).uppercase().trimEnd('.'), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.onAccent)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Text(d.dayOfWeek.getDisplayName(TextStyle.FULL, deAT), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                if (day.mode == TrackingMode.WALKING_TEST) Text("Test beim Gehen", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
            }
            Text("${Format.runs(day.runCount)} · ${Format.altitude(day.descent)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
            Text(Format.speed(day.maxSpeed), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
        }
        DayReliefView(relief, Modifier.width(84.dp).height(40.dp), lineWidth = 1.8.dp)
    }
}

// MARK: Rekorde

@Composable
private fun RecordsPage(totals: SeasonTotals?, t: TechniqueTotals?) {
    val nav = navigator
    PageScroll {
        if (t != null && t.hasTechnique) {
            SectionTitle("Technik-Bestwerte")
            val stickers = listOfNotNull<@Composable (Modifier) -> Unit>(
                t.hardestTurn?.let { b -> { m -> RecordSticker("Härtester Schwung", Format.decimal(b.value, 2), "G", "dein stärkster Schwung", b, Icons.Filled.Bolt, AppColors.markerSoft, m) } },
                t.deepestLean?.let { b -> { m -> RecordSticker("Tiefste Kurvenlage", Format.decimal(b.value, 1), "°", "am tiefsten gelegen", b, Icons.Filled.DownhillSkiing, AppColors.violetSoft, m) } },
                t.longestJump?.let { b -> { m -> RecordSticker("Längster Sprung", Format.decimal(b.value, 1), "s", "in der Luft", b, Icons.Filled.Flight, AppColors.cobaltSoft, m) } },
                t.highestJump?.takeIf { it.value > 0 }?.let { b -> { m -> RecordSticker("Höchster Sprung", Format.decimal(b.value, 1), "m", "über dem Schnee", b, Icons.Filled.Height, AppColors.cobaltSoft, m) } },
            )
            TileGrid(2, stickers)
        }
        val entries = totals?.records?.orderedEntries.orEmpty()
        if (entries.isNotEmpty()) {
            SectionTitle("Lifttickets deiner Rekorde")
            RecordList(entries)
        } else {
            Text("Rekorde gibt es nach dem ersten Skitag (Testtage beim Gehen zählen nicht)", fontSize = 13.sp, color = AppColors.textSecondary)
        }
    }
}

/** Großer Bestwert als Sticker mit Skizzen-Notiz, führt zum Tag. */
@Composable
private fun RecordSticker(
    title: String, value: String, unit: String, note: String, best: TechniqueTotals.Best,
    icon: androidx.compose.ui.graphics.vector.ImageVector, fill: Color, modifier: Modifier,
) {
    val nav = navigator
    AppCard(modifier.pressable { nav.push(Screen.DayDetail(best.dayID)) }, padding = Spacing.m, fill = fill) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(30.dp).background(Color.White, CircleShape).border(1.5.dp, AppColors.outline, CircleShape), contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = AppColors.ink, modifier = Modifier.size(16.dp))
            }
            Spacer(Modifier.weight(1f))
            Icon(Icons.AutoMirrored.Filled.CallMade, null, tint = AppColors.ink, modifier = Modifier.size(14.dp))
        }
        Text(title, style = AppText.eyebrow, color = AppColors.ink.copy(alpha = 0.75f), maxLines = 1)
        BigNumber(value, unit, AppText.metric)
        Text(note, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, fontStyle = FontStyle.Italic, fontFamily = FontFamily.Serif, color = AppColors.ink)
        Text("Abfahrt ${best.run} · ${shortDate(best.date)}", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.ink.copy(alpha = 0.75f))
    }
}

fun RecordBook.Entry.title(): String = when (kind) {
    RecordBook.Entry.Kind.TOP_SPEED -> "Höchsttempo"
    RecordBook.Entry.Kind.FASTEST_RUN -> "Schnellste Abfahrt (Ø)"
    RecordBook.Entry.Kind.LONGEST_RUN -> "Längste Abfahrt"
    RecordBook.Entry.Kind.BIGGEST_RUN_DESCENT -> "Höhenmeter in einer Abfahrt"
    RecordBook.Entry.Kind.MOST_DESCENT_DAY -> "Höhenmeter an einem Tag"
    RecordBook.Entry.Kind.MOST_RUNS_DAY -> "Abfahrten an einem Tag"
    RecordBook.Entry.Kind.HIGHEST_POINT -> "Höchster Punkt"
}

fun RecordBook.Entry.valueText(): String = when (kind) {
    RecordBook.Entry.Kind.TOP_SPEED, RecordBook.Entry.Kind.FASTEST_RUN -> Format.speed(value)
    RecordBook.Entry.Kind.LONGEST_RUN -> Format.distance(value)
    RecordBook.Entry.Kind.BIGGEST_RUN_DESCENT, RecordBook.Entry.Kind.MOST_DESCENT_DAY, RecordBook.Entry.Kind.HIGHEST_POINT -> Format.altitude(value)
    RecordBook.Entry.Kind.MOST_RUNS_DAY -> "${value.toInt()}"
}

private fun RecordBook.Entry.icon() = when (kind) {
    RecordBook.Entry.Kind.TOP_SPEED -> Icons.Filled.Speed
    RecordBook.Entry.Kind.FASTEST_RUN -> Icons.Filled.Bolt
    RecordBook.Entry.Kind.LONGEST_RUN -> Icons.Filled.Straighten
    RecordBook.Entry.Kind.BIGGEST_RUN_DESCENT, RecordBook.Entry.Kind.MOST_DESCENT_DAY -> Icons.Filled.SouthEast
    RecordBook.Entry.Kind.MOST_RUNS_DAY -> Icons.Filled.DownhillSkiing
    RecordBook.Entry.Kind.HIGHEST_POINT -> Icons.Filled.Landscape
}

/** Der erste Rekord als Liftticket, die übrigen als halbe Kacheln. Antippen öffnet den Tag. */
@Composable
internal fun RecordList(entries: List<RecordBook.Entry>) {
    val nav = navigator
    val first = entries.firstOrNull() ?: return
    RecordTicket(first) { nav.push(Screen.DayDetail(first.dayID)) }
    TileGrid(2, entries.drop(1).map { e -> { m: Modifier -> RecordTile(e, m) { nav.push(Screen.DayDetail(e.dayID)) } } })
}

@Composable
private fun RecordTile(entry: RecordBook.Entry, modifier: Modifier, onClick: () -> Unit) {
    AppCard(modifier.pressable(onClick), padding = Spacing.m) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(28.dp).background(AppColors.gradient(AppColors.cobalt), CircleShape), contentAlignment = Alignment.Center) {
                Icon(entry.icon(), null, tint = AppColors.onAccent, modifier = Modifier.size(16.dp))
            }
            Spacer(Modifier.weight(1f))
            Text(shortDate(entry.date), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary, maxLines = 1)
        }
        BigNumber(formatted = entry.valueText(), style = AppText.metricSmall)
        Text(entry.title(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 2)
    }
}

/** Ein Rekord als Liftticket: Abriss links mit Symbol, rechts Titel, Wert und Datum. */
@Composable
internal fun RecordTicket(entry: RecordBook.Entry, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Radius.m)
    Row(
        Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min).pressable(onClick)
            .background(AppColors.gradient(AppColors.surfaceRaised), shape).border(1.5.dp, AppColors.outline, shape),
    ) {
        Box(
            Modifier.width(64.dp).fillMaxHeight().background(AppColors.gradient(AppColors.violet), RoundedCornerShape(topStart = Radius.m, bottomStart = Radius.m)),
            contentAlignment = Alignment.Center,
        ) { Icon(entry.icon(), null, tint = AppColors.onAccent, modifier = Modifier.size(22.dp)) }
        Canvas(Modifier.width(1.dp).fillMaxHeight()) {
            drawLine(AppColors.ink.copy(alpha = 0.5f), Offset(0f, 0f), Offset(0f, size.height), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx())))
        }
        Column(Modifier.weight(1f).padding(horizontal = Spacing.l, vertical = Spacing.m), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
            Text(entry.title(), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 2)
            Row(verticalAlignment = Alignment.Bottom) {
                BigNumber(formatted = entry.valueText(), style = AppText.metric)
                Spacer(Modifier.weight(1f))
                Text(shortDate(entry.date), fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
            }
        }
    }
}


// MARK: Trends

enum class TrendMetric(val title: String, val needsMotion: Boolean) {
    DESCENT("Höhenmeter", false), TOP_SPEED("Tempo", false), LEAN("Kurvenlage", true), FORCE("G-Kraft", true);

    fun value(d: TechniqueTotals.Day): Double? = when (this) {
        DESCENT -> d.descent
        TOP_SPEED -> d.topSpeed * 3.6
        LEAN -> d.averageLean
        FORCE -> d.maxG
    }

    fun format(v: Double): String = when (this) {
        DESCENT -> Format.altitude(v)
        TOP_SPEED -> Format.decimal(v, 1) + " km/h"
        LEAN -> Format.decimal(v, 1) + "°"
        FORCE -> Format.decimal(v, 2) + " G"
    }

    val chartTitle: String get() = when (this) {
        LEAN -> "Ø stärkste Kurvenlage je Tag"
        FORCE -> "Härtester Schwung je Tag"
        TOP_SPEED -> "Spitze je Tag"
        DESCENT -> "Bergab je Tag"
    }
}

@Composable
private fun TrendsPage(t: TechniqueTotals?) {
    var metric by remember { mutableStateOf(TrendMetric.DESCENT) }
    PageScroll {
        if (t == null || t.days.isEmpty()) {
            Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            return@PageScroll
        }
        GroupPicker(metric, TrendMetric.entries.filter { t.hasTechnique || !it.needsMotion }.map { it to it.title }, { metric = it })
        TrendCard(metric, t.days)
        t.days.mapNotNull { it.maxG }.maxOrNull()?.let { ForceScale(it) }
        Doodle(DoodleKind.SKIS, 140.dp, Modifier.align(Alignment.CenterHorizontally))
    }
}

/** Wert je Skitag als Linie mit Punkten, gestrichelte Trendlinie und „+16 %“. Antippen zeigt den Wert des Tages. */
@Composable
private fun TrendCard(metric: TrendMetric, days: List<TechniqueTotals.Day>) {
    val points = days.mapIndexedNotNull { i, d -> metric.value(d)?.let { Triple(i, d.date, it) } }
    val values = points.map { it.third }
    val trend = TechniqueTotals.trend(values)
    val change = trend?.let { (a, b) -> if (a > 0) (b - a) / a else null }
    var selected by remember(metric) { mutableStateOf<Int?>(null) }
    AppCard {
        Text(metric.chartTitle, style = AppText.eyebrow, color = AppColors.textSecondary)
        values.lastOrNull()?.let { last ->
            BigNumber(formatted = metric.format(selected?.let { values.getOrNull(it) } ?: last), style = AppText.hero)
        }
        change?.let { ch ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                StickerChip((if (ch >= 0) "+" else "") + Format.integer(ch * 100) + " %", if (ch >= 0) Icons.Filled.ArrowOutward else Icons.Filled.SouthEast, if (ch >= 0) AppColors.marker else AppColors.cobaltSoft)
                Text(if (ch >= 0) "Trend nach oben über ${points.size} Tage" else "Trend nach unten über ${points.size} Tage", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
        }
        if (points.size < 2) {
            Text("Für einen Trend braucht es mindestens zwei Skitage mit diesem Wert.", fontSize = 13.sp, color = AppColors.textSecondary)
            return@AppCard
        }
        val lo = minOf(values.min(), trend?.let { minOf(it.first, it.second) } ?: values.min())
        val hi = maxOf(values.max(), trend?.let { maxOf(it.first, it.second) } ?: values.max())
        val range = maxOf(hi - lo, 1e-6)
        Canvas(
            Modifier.fillMaxWidth().height(180.dp).pointerInput(points.size) {
                detectTapGestures { o ->
                    val i = ((o.x / size.width) * (values.size - 1)).roundToInt().coerceIn(0, values.size - 1)
                    selected = if (selected == i) null else i
                }
            },
        ) {
            val pad = 10.dp.toPx()
            fun x(i: Int) = pad + (size.width - pad * 2) * i / (values.size - 1)
            fun y(v: Double) = (pad + (1 - (v - lo) / range) * (size.height - pad * 2)).toFloat()
            for (k in 0..3) {
                val gy = pad + (size.height - pad * 2) * k / 3
                drawLine(AppColors.stroke, Offset(0f, gy), Offset(size.width, gy), 1.dp.toPx())
            }
            val line = Path().apply {
                values.forEachIndexed { i, v -> if (i == 0) moveTo(x(i), y(v)) else lineTo(x(i), y(v)) }
            }
            drawPath(line, AppColors.ink, style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            trend?.let { (a, b) ->
                drawLine(AppColors.cobaltDeep, Offset(x(0), y(a)), Offset(x(values.size - 1), y(b)), 2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())))
            }
            values.forEachIndexed { i, v ->
                val sel = i == selected
                drawCircle(if (sel) AppColors.marker else AppColors.cobalt, (if (sel) 7 else 4).dp.toPx(), Offset(x(i), y(v)))
                if (sel) drawCircle(AppColors.outline, 7.dp.toPx(), Offset(x(i), y(v)), style = Stroke(1.5.dp.toPx()))
            }
        }
        Row {
            Text(shortDate(points.first().second), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text("– – Trend", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.cobaltDeep)
            Spacer(Modifier.weight(1f))
            Text(shortDate(points.last().second), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
        }
    }
}

/** Einordnung der G-Kraft: „Die meisten kommen auf 0,3–0,6 G …“. */
@Composable
private fun ForceScale(value: Double) {
    val maxG = 1.6
    AppCard {
        Text("Kräfte", style = AppText.eyebrow, color = AppColors.textSecondary)
        Text(
            when {
                value > 0.6 -> "Die meisten kommen auf 0,3–0,6 G. Du liegst darüber!"
                value >= 0.3 -> "Die meisten kommen auf 0,3–0,6 G. Du bist mittendrin."
                else -> "Die meisten kommen auf 0,3–0,6 G. Da geht noch was."
            },
            fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary,
        )
        BoxWithConstraints(Modifier.fillMaxWidth().height(36.dp)) {
            val w = maxWidth
            Box(Modifier.align(Alignment.BottomStart).padding(bottom = 3.dp).fillMaxWidth().height(10.dp).background(AppColors.field, CircleShape))
            Box(Modifier.align(Alignment.BottomStart).padding(bottom = 3.dp).offset(x = w * (0.3 / maxG).toFloat()).width(w * (0.3 / maxG).toFloat()).height(10.dp).background(AppColors.cobaltSoft, CircleShape))
            Box(Modifier.align(Alignment.BottomStart).padding(bottom = 3.dp).offset(x = w * (1.2 / maxG).toFloat()).width(w * (0.4 / maxG).toFloat()).height(10.dp).background(AppColors.marker.copy(alpha = 0.6f), CircleShape))
            val x = minOf(w - 16.dp, w * (minOf(value, maxG) / maxG).toFloat() - 8.dp)
            Column(Modifier.offset(x = maxOf(x, 0.dp)), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("Du", fontSize = 11.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.ink)
                Box(Modifier.size(16.dp).background(AppColors.cobalt, CircleShape).border(2.dp, AppColors.outline, CircleShape))
            }
        }
        Row {
            Text("0 G", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text("die meisten", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text("Rennfahrer", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
        }
    }
}

// MARK: Sprünge

@Composable
private fun JumpsPage(t: TechniqueTotals?) {
    val nav = navigator
    PageScroll {
        if (t == null) {
            Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            return@PageScroll
        }
        TileGrid(
            2,
            listOf(
                { m -> StatTile("Sprünge", "${t.totalJumps}", m, icon = Icons.Filled.ArrowOutward, chart = MiniChart.Bars(t.days.map { it.jumps.size.toDouble() })) },
                { m -> StatTile("Airtime gesamt", Format.decimal(t.totalAirtime, 1) + " s", m, icon = Icons.Filled.Timer) },
                { m -> StatTile("Längster", Format.decimal(t.longestJump?.value ?: 0.0, 1) + " s", m, icon = Icons.Filled.Flight) },
                { m -> StatTile("Höchster", Format.decimal(t.highestJump?.value ?: 0.0, 1) + " m", m, icon = Icons.Filled.Height) },
            ),
        )
        AppCard {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("Sprünge je Tag", style = AppText.eyebrow, color = AppColors.textPrimary)
                Spacer(Modifier.weight(1f))
                if (t.totalJumps > 0) SketchNote("dein bester Tag!")
            }
            JumpDotChart(t.days) { nav.push(Screen.DayDetail(it)) }
        }
        if (t.totalJumps == 0) {
            Banner(
                "Sprünge erkennt die App mit Bewegungssensoren (Profil „Ausgewogen“ mit Technik-Analyse, „Technik“ oder „Maximal“).",
                AppColors.accentText, Icons.Filled.Info,
            )
        }
    }
}

/** Sprünge je Tag als gestapelte Punkte; der beste Tag ist kobalt und eingekringelt. */
@Composable
private fun JumpDotChart(days: List<TechniqueTotals.Day>, onSelect: (String) -> Unit) {
    val maxJumps = days.maxOfOrNull { it.jumps.size } ?: 0
    val unit = maxOf(1, ceil(maxJumps / 8.0).toInt())
    val best = days.maxByOrNull { it.jumps.size }?.id
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Row(verticalAlignment = Alignment.Bottom) {
            for (day in days) {
                val dots = ceil(day.jumps.size / unit.toDouble()).toInt()
                val isBest = day.id == best && day.jumps.isNotEmpty()
                Column(
                    Modifier.weight(1f).pressable { onSelect(day.id) },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    if (isBest) Text("${day.jumps.size}", fontSize = 11.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.accentText)
                    repeat(dots) { k ->
                        Box(contentAlignment = Alignment.Center) {
                            Box(Modifier.size(9.dp).background(if (isBest) AppColors.cobalt else AppColors.ink.copy(alpha = 0.75f), CircleShape))
                            if (isBest && k == dots - 1) Box(Modifier.size(20.dp).border(1.5.dp, AppColors.ink, CircleShape))
                        }
                    }
                    if (dots == 0) {
                        Canvas(Modifier.size(9.dp)) {
                            drawCircle(AppColors.quiet, size.minDimension / 2, style = Stroke(1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 2.dp.toPx()))))
                        }
                    }
                }
            }
        }
        if (days.isNotEmpty()) {
            Row {
                Text(shortDate(days.first().date), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
                Spacer(Modifier.weight(1f))
                Text("1 Punkt = $unit ${if (unit == 1) "Sprung" else "Sprünge"}", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
                Spacer(Modifier.weight(1f))
                Text(shortDate(days.last().date), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textTertiary)
            }
        }
    }
}
