package com.greg.skitracker.features.mountain

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.OpenInBrowser
import androidx.compose.material.icons.filled.TableChart
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.greg.skitracker.app.container
import com.greg.skitracker.core.domain.BusPlan
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.features.profile.HomeDialog
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.coroutines.delay

/** Berg → „Bus“: alle Fahrten zwischen Skigebiet und Ferienwohnung, ganz ohne Netz. */
@Composable
internal fun BusPage(plan: BusPlan) {
    val context = LocalContext.current
    val c = context.container
    val home by c.settings.home.collectAsState()
    val now by produceState(LocalDateTime.now(ZONE)) { while (true) { delay(10_000); value = LocalDateTime.now(ZONE) } }
    var toHome by rememberSaveable { mutableStateOf(true) }
    var day by rememberSaveable { mutableIntStateOf(0) }
    var showsEarlier by rememberSaveable { mutableStateOf(false) }
    var expanded by rememberSaveable { mutableStateOf<String?>(null) }
    var showsPlans by rememberSaveable { mutableStateOf(false) }
    var editsHome by remember { mutableStateOf(false) }
    /** Gerade gewählte Haltestelle: true = daheim, false = am Skigebiet. */
    var choosing by remember { mutableStateOf<Boolean?>(null) }

    val homeStop = home.stop ?: home.point?.let { plan.nearestStop(it)?.name }
    /** Die Ferienwohnung selbst ist gewählt, keine andere Haltestelle. */
    val usesHome = home.stop == null && homeStop != null
    val valleyStop = home.valleyStop ?: plan.valley

    PageScroll {
        GroupPicker(toHome, listOf(true to "Nach Hause", false to "Zum Skigebiet"), { toHome = it; expanded = null })
        AppCard(padding = Spacing.m) {
            val rows = listOf(false to valleyStop, true to homeStop)
            (if (toHome) rows else rows.reversed()).forEachIndexed { i, (isHome, stop) ->
                if (i > 0) HorizontalDivider(color = AppColors.stroke)
                StopRow(if (i == 0) "Von" else "Nach", stop ?: "Haltestelle wählen", isHome && usesHome) { choosing = isHome }
            }
        }
        if (homeStop == null && home.point != null) {
            Banner("In der Nähe deiner Ferienwohnung hält kein Bus. Wähl oben eine Haltestelle.", icon = Icons.Filled.Info)
        } else if (homeStop == null) {
            SecondaryButton("Ferienwohnung eintragen", icon = Icons.Filled.Home) { editsHome = true }
        } else {
            val from = if (toHome) valleyStop else homeStop
            val to = if (toHome) homeStop else valleyStop
            val date = now.toLocalDate().plusDays(day.toLong())
            val minute = now.hour * 60 + now.minute
            val all = remember(from, to, date) { plan.journeys(from, to, date) }
            val upcoming = if (day == 0) all.filter { it.departure >= minute } else all
            val earlier = all.size - upcoming.size
            if (day == 0) upcoming.firstOrNull()?.let { NextBusCard(it, it.departure - minute) }
            GroupPicker(
                day, listOf(0 to "Heute", 1 to "Morgen", 2 to now.plusDays(2).dayOfWeek.getDisplayName(TextStyle.FULL, Locale.GERMAN)),
                { day = it; expanded = null },
            )
            when {
                !plan.covers(date) -> Banner("Der Plan gilt nur im Winter 2026/27, bis ${plan.end.split("-").reversed().joinToString(".")}.", icon = Icons.Filled.Info)
                all.isEmpty() -> Banner("Zwischen diesen Haltestellen fährt an diesem Tag kein direkter Bus.", icon = Icons.Filled.Info)
                upcoming.isEmpty() -> Banner("Heute fährt kein Bus mehr. Der letzte war um ${BusPlan.clock(all.last().departure)}.", icon = Icons.Filled.Info)
            }
            if (earlier > 0) SecondaryButton(if (showsEarlier) "Frühere ausblenden" else "Frühere zeigen ($earlier)", icon = Icons.Filled.History) { showsEarlier = !showsEarlier }
            val shown = if (showsEarlier) all else upcoming
            if (shown.isNotEmpty()) {
                SectionTitle("${shown.size} Fahrten")
                AppCard(padding = Spacing.m) {
                    shown.forEachIndexed { i, j ->
                        if (i > 0) HorizontalDivider(color = AppColors.field)
                        val id = "${j.line}-${j.departure}-${j.arrival}"
                        JourneyRow(j, gone = day == 0 && j.departure < minute, open = expanded == id) { expanded = if (expanded == id) null else id }
                    }
                }
            }
        }
        SecondaryButton("Ganze Fahrpläne", icon = Icons.Filled.TableChart) { showsPlans = true }
        SecondaryButton("Offizieller Fahrplan", icon = Icons.Filled.OpenInBrowser) {
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(plan.url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        }
    }
    if (showsPlans) BusTimetables(plan, homeStop) { showsPlans = false }
    if (editsHome) HomeDialog { editsHome = false }
    choosing?.let { isHome ->
        StopDialog(
            plan, if (isHome) homeStop else valleyStop, home.point, isHome && usesHome, { choosing = null },
            onHome = {
                c.settings.updateHome { it.copy(stop = null) }
                if (!isHome) toHome = !toHome   // die Wohnung steht dann in der angetippten Zeile
                choosing = null; expanded = null
            },
        ) { name ->
            c.settings.updateHome { if (isHome) it.copy(stop = name) else it.copy(valleyStop = name) }
            choosing = null; expanded = null
        }
    }
}

private val ZONE: ZoneId = ZoneId.of("Europe/Vienna")

@Composable
private fun StopRow(label: String, stop: String, isHome: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClick = onClick),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Text(label, Modifier.width(40.dp), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        Column(Modifier.weight(1f).padding(vertical = Spacing.xs)) {
            if (isHome) Text("Ferienwohnung", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text(
                stop, fontSize = if (isHome) 13.sp else 15.sp, fontWeight = if (isHome) FontWeight.SemiBold else FontWeight.Bold,
                color = if (isHome) AppColors.textSecondary else AppColors.textPrimary,
            )
        }
        Icon(Icons.Filled.UnfoldMore, "Haltestelle ändern", tint = AppColors.textTertiary, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun NextBusCard(next: BusPlan.Journey, minutes: Int) {
    AppCard(fill = AppColors.cobalt) {
        Text("Nächster Bus", style = AppText.eyebrow, color = AppColors.onAccent)
        Text(if (minutes == 0) "jetzt" else if (minutes < 60) "in $minutes min" else "in ${minutes / 60} h ${minutes % 60} min", style = AppText.display, color = AppColors.onAccent)
        Text("${BusPlan.clock(next.departure)} ab, ${BusPlan.clock(next.arrival)} an · ${lineName(next.line)}", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.onAccent)
    }
}

private fun lineName(line: String) = if (line == "12") "Skibus 12" else "Linie $line"

/** Eine Fahrt; aufgeklappt mit allen Halten. */
@Composable
private fun JourneyRow(j: BusPlan.Journey, gone: Boolean, open: Boolean, onClick: () -> Unit) {
    val color = if (gone) AppColors.textTertiary else AppColors.textPrimary
    Column(Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Text(BusPlan.clock(j.departure), style = AppText.metricSmall, color = color)
            Icon(Icons.AutoMirrored.Filled.ArrowForward, "an", tint = AppColors.textTertiary, modifier = Modifier.size(14.dp))
            Text(BusPlan.clock(j.arrival), Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (gone) color else AppColors.textSecondary)
            StickerChip(lineName(j.line), fill = if (j.line == "12") AppColors.marker else AppColors.cobaltSoft)
            Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, if (open) "Halte ausblenden" else "Alle Halte zeigen", tint = AppColors.textTertiary)
        }
        if (open) Column(Modifier.padding(bottom = Spacing.m), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            for (call in j.calls) Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Text(BusPlan.clock(call.minute), Modifier.width(48.dp), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = color)
                Text(call.stop, fontSize = 14.sp, color = color)
            }
        }
    }
}

/** Ferienwohnung oder eine Haltestelle aus dem ganzen Plan wählen. */
@Composable
private fun StopDialog(
    plan: BusPlan, selected: String?, home: GeoPoint?, isHome: Boolean, onDismiss: () -> Unit, onHome: () -> Unit, onPick: (String) -> Unit,
) {
    var editsHome by remember { mutableStateOf(false) }
    if (editsHome) { HomeDialog { editsHome = false }; return }
    val nearest = home?.let { plan.nearestStop(it)?.name }
    @Composable fun Choice(text: String, chosen: Boolean, detail: String? = null, onClick: () -> Unit) {
        Column(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = Spacing.m)) {
            Text(text, fontSize = 16.sp, fontWeight = if (chosen) FontWeight.ExtraBold else FontWeight.SemiBold, color = if (chosen) AppColors.accentText else AppColors.textPrimary)
            if (detail != null) Text(detail, fontSize = 13.sp, color = AppColors.textSecondary)
        }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onDismiss) { Text("Abbrechen") } },
        title = { Text("Haltestelle wählen") },
        text = {
            LazyColumn(Modifier.heightIn(max = 420.dp)) {
                if (nearest != null) item { Choice("Ferienwohnung", isHome, nearest, onHome) }
                item {
                    Choice(if (home == null) "Ferienwohnung eintragen" else "Ferienwohnung ändern", false) { editsHome = true }
                    HorizontalDivider(color = AppColors.stroke)
                }
                items(plan.stops, key = { it.name }) { stop -> Choice(stop.name, stop.name == selected && !isHome) { onPick(stop.name) } }
            }
        },
    )
}

/** Die ganzen Fahrpläne beider Linien als Tabelle, wie auf dem Aushang: Halte links, jede Fahrt eine Spalte. */
@Composable
private fun BusTimetables(plan: BusPlan, homeStop: String?, onDismiss: () -> Unit) {
    val now = remember { LocalDateTime.now(ZONE) }
    var line by rememberSaveable { mutableStateOf(plan.lines.first()) }
    var up by rememberSaveable { mutableStateOf(true) }
    var day by rememberSaveable { mutableIntStateOf(0) }
    val date = now.toLocalDate().plusDays(day.toLong())
    val table = remember(line, up, date) { plan.timetable(line, up, date) }
    // Die erste Fahrt, die heute noch irgendwo unterwegs ist
    val current = if (day == 0) table.trips.indexOfFirst { (it.filterNotNull().lastOrNull() ?: 0) >= now.hour * 60 + now.minute } else -1
    val columns = remember(table) { LazyListState(maxOf(0, current)) }
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(AppColors.page)) {
            ScreenHeader("Fahrpläne", onBack = onDismiss)
            Column(Modifier.padding(horizontal = Spacing.m).padding(bottom = Spacing.s), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                GroupPicker(line, plan.lines.map { it to lineName(it) }, { line = it })
                GroupPicker(up, listOf(true, false).map { it to "Nach ${plan.destination(line, it)}" }, { up = it })
                GroupPicker(day, (0..6).map { it to if (it == 0) "Heute" else now.plusDays(it.toLong()).dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.GERMAN).take(2) }, { day = it })
                if (table.trips.isEmpty()) Banner(if (plan.covers(date)) "An diesem Tag fährt hier kein Bus." else "Für diesen Tag gibt es keinen Plan.", icon = Icons.Filled.Info)
            }
            @Composable fun Cell(row: Int, text: String, bold: Boolean) = Box(
                Modifier.height(ROW).fillMaxWidth()
                    .background(if (table.stops[row] == homeStop) AppColors.cobaltSoft else if (row % 2 == 1) AppColors.stroke else AppColors.surface)
                    .padding(horizontal = Spacing.s),
                contentAlignment = Alignment.CenterStart,
            ) { Text(text, fontSize = 13.sp, fontWeight = if (bold) FontWeight.Bold else FontWeight.Medium, color = AppColors.textPrimary, maxLines = 1) }
            Row(Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding()) {
                Column(Modifier.width(170.dp)) { table.stops.forEachIndexed { row, stop -> Cell(row, stop, true) } }
                // Nur sichtbare Spalten werden gezeichnet, die Höhe steht fest.
                LazyRow(Modifier.weight(1f).height(ROW * table.stops.size), columns) {
                    itemsIndexed(table.trips) { i, trip ->
                        Column(Modifier.width(54.dp)) { trip.forEachIndexed { row, minute -> Cell(row, minute?.let(BusPlan::clock) ?: "–", i == current) } }
                    }
                }
            }
        }
    }
}

private val ROW = 32.dp
