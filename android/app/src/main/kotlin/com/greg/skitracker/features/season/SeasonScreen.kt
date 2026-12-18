package com.greg.skitracker.features.season

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.store.SeasonTotals
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.Stat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId

/** Summen, Rekorde und Pisten-Sammlung, neu berechnet, sobald sich die Skitage ändern. */
@Composable
fun rememberSeasonTotals(): SeasonTotals? {
    val c = LocalContext.current.container
    val days by c.store.days.collectAsState()
    val key = days.filter { !it.isActive }.map { it.id to it.segmentsVersion }
    val totals by produceState<SeasonTotals?>(null, key) {
        value = withContext(Dispatchers.Default) { SeasonTotals.compute(c.store, c.defaultResort) }
    }
    return totals
}

/** Saison: alle Skitage mit Summen und Rekorden (wie `SeasonView.swift`). */
@Composable
fun SeasonScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val days by c.store.days.collectAsState()
    val finished = days.filter { !it.isActive }
    val totals = rememberSeasonTotals()
    LazyColumn(
        Modifier.fillMaxSize().statusBarsPadding(),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(Spacing.l),
        verticalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Saison", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                Spacer(Modifier.weight(1f))
                IconButton(onClick = { nav.push(Screen.Settings) }) { Icon(Icons.Filled.Settings, "Einstellungen", tint = AppColors.textPrimary) }
            }
        }
        item { SeasonHeader(totals, finished) }
        item { SectionTitle("Rekorde") }
        val records = totals?.records?.orderedEntries.orEmpty()
        if (records.isEmpty()) {
            item { Text("Rekorde gibt es nach dem ersten Skitag (Testtage beim Gehen zählen nicht)", color = AppColors.textSecondary, style = MaterialTheme.typography.bodySmall) }
        } else {
            items(records) { entry -> RecordRow(entry) { nav.push(Screen.DayDetail(entry.dayID)) } }
        }
        item { SectionTitle("Skitage") }
        if (finished.isEmpty()) {
            item {
                Column(Modifier.fillMaxWidth().padding(vertical = Spacing.xl), horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(Icons.Filled.CalendarMonth, null, Modifier.size(40.dp), tint = AppColors.textTertiary)
                    Text("Noch keine Skitage", style = MaterialTheme.typography.titleMedium, color = AppColors.textPrimary)
                    Text("Starte unter „Heute“ deinen ersten Skitag.", color = AppColors.textSecondary)
                }
            }
        }
        items(finished, key = { it.id }) { day -> DayRow(day) { nav.push(Screen.DayDetail(day.id)) } }
        item { Spacer(Modifier.height(Spacing.xl)) }
    }
}

private fun seasonTitle(days: List<DayRecord>): String {
    val first = days.firstOrNull()?.startDate ?: return "Saison"
    val d = Instant.ofEpochMilli((first * 1000).toLong()).atZone(ZoneId.systemDefault())
    val start = if (d.monthValue >= 7) d.year else d.year - 1
    return "Winter $start/${(start + 1) % 100}"
}

@Composable
private fun SeasonHeader(totals: SeasonTotals?, days: List<DayRecord>) {
    AppCard {
        Text(seasonTitle(days), color = AppColors.textSecondary)
        Text(Format.altitude(totals?.descent ?: 0.0), fontSize = 44.sp, fontWeight = FontWeight.Light, color = AppColors.textPrimary)
        Text(
            totals?.let { if (it.days == 1) "bergab an 1 Skitag" else "bergab an ${it.days} Skitagen" } ?: " ",
            color = AppColors.textSecondary,
        )
        Spacer(Modifier.height(Spacing.s))
        Row {
            Stat("Abfahrten", "${totals?.runs ?: 0}", Modifier.weight(1f))
            Stat("Liftfahrten", "${totals?.lifts ?: 0}", Modifier.weight(1f))
            Stat("Strecke", Format.distance(totals?.distance ?: 0.0), Modifier.weight(1f))
        }
    }
}

fun RecordBook.Entry.title(): String = when (kind) {
    RecordBook.Entry.Kind.TOP_SPEED -> "Höchsttempo"
    RecordBook.Entry.Kind.FASTEST_RUN -> "Schnellste Abfahrt (Ø)"
    RecordBook.Entry.Kind.LONGEST_RUN -> "Längste Abfahrt"
    RecordBook.Entry.Kind.BIGGEST_RUN_DESCENT -> "Meiste Höhenmeter am Stück"
    RecordBook.Entry.Kind.MOST_DESCENT_DAY -> "Meiste Höhenmeter an einem Tag"
    RecordBook.Entry.Kind.MOST_RUNS_DAY -> "Meiste Abfahrten an einem Tag"
    RecordBook.Entry.Kind.HIGHEST_POINT -> "Höchster Punkt"
}

fun RecordBook.Entry.valueText(): String = when (kind) {
    RecordBook.Entry.Kind.TOP_SPEED, RecordBook.Entry.Kind.FASTEST_RUN -> Format.speed(value)
    RecordBook.Entry.Kind.LONGEST_RUN -> Format.distance(value)
    RecordBook.Entry.Kind.BIGGEST_RUN_DESCENT, RecordBook.Entry.Kind.MOST_DESCENT_DAY, RecordBook.Entry.Kind.HIGHEST_POINT -> Format.altitude(value)
    RecordBook.Entry.Kind.MOST_RUNS_DAY -> "${value.toInt()}"
}

@Composable
private fun RecordRow(entry: RecordBook.Entry, onClick: () -> Unit) {
    AppCard(padding = Spacing.m, onClick = onClick) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Icon(Icons.Filled.EmojiEvents, null, tint = AppColors.record)
            Column(Modifier.weight(1f)) {
                Text(entry.title(), color = AppColors.textPrimary, fontWeight = FontWeight.Medium)
                Text(Format.shortDay(entry.date), style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
            }
            Text(entry.valueText(), style = MaterialTheme.typography.titleMedium, color = AppColors.record)
        }
    }
}

@Composable
private fun DayRow(day: DayRecord, onClick: () -> Unit) {
    AppCard(padding = Spacing.m, onClick = onClick) {
        Text(Format.day(day.startDate), fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
        if (day.mode == TrackingMode.WALKING_TEST) Text("Test beim Gehen", style = MaterialTheme.typography.labelMedium, color = AppColors.accent)
        Text(
            "${day.runCount} Abfahrten · ${Format.altitude(day.descent)} · ${Format.speed(day.maxSpeed)}",
            style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
        )
        day.note?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary) }
    }
}
