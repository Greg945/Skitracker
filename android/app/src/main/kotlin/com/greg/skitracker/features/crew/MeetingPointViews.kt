package com.greg.skitracker.features.crew

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.core.crew.CrewLive
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.core.routing.WayHome
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

/** Treffpunkt der Crew: anzeigen, hinführen, setzen oder aufheben. */
@Composable
fun MeetingPointCard() {
    val c = LocalContext.current.container
    val live by c.crewLive.state.collectAsState()
    var choosing by remember { mutableStateOf(false) }
    val meet = live.meetingPoint
    AppCard(padding = Spacing.m) {
        Text("Treffpunkt", style = AppText.eyebrow, color = AppColors.textSecondary)
        if (meet != null) {
            Text(meet.title.ifBlank { "Treffpunkt" }, style = AppText.title, color = AppColors.textPrimary)
            Text(meetingDetail(live), fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                PrimaryButton("Hinführen", Modifier.weight(1f), Icons.Filled.Navigation) {
                    meet.point?.let { c.router.guide(NavigationService.Goal.Point(it, meet.title.ifBlank { "Treffpunkt" })) }
                }
                SecondaryButton("Ändern", Modifier.weight(1f)) { choosing = true }
            }
            SecondaryButton("Treffpunkt aufheben", Modifier.fillMaxWidth(), tint = AppColors.danger) { c.crewLive.clearMeetingPoint() }
        } else {
            Text("Macht aus, wo ihr euch trefft. Alle in der Crew sehen ihn auf der Karte und können sich hinführen lassen.",
                fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            SecondaryButton("Treffpunkt ausmachen", Modifier.fillMaxWidth(), Icons.Filled.Flag) { choosing = true }
        }
    }
    if (choosing) MeetingPointPicker { choosing = false }
}

private fun meetingDetail(live: CrewLive.State): String {
    val meet = live.meetingPoint ?: return ""
    val who = live.meetingHost?.name ?: "dir"
    val at = meet.at?.let { "um ${Format.time(it)} · " } ?: ""
    return "${at}gesetzt von $who um ${Format.time(meet.t)}"
}

private class Choice(val title: String, val point: GeoPoint, val detail: String)

/** Ort und Uhrzeit wählen: eigener Standort, eine Hütte oder eine Talstation. */
@Composable
private fun MeetingPointPicker(onDismiss: () -> Unit) {
    val c = LocalContext.current.container
    var time by remember { mutableStateOf<LocalTime?>(null) }
    val choices = remember {
        buildList {
            val here = c.tracking.latestLocation()?.first?.coordinate ?: c.crewLocation.lastPoint()
            here?.let { add(Choice("Bei mir", it, "Dein aktueller Standort")) }
            c.defaultResort?.let { resort ->
                for (b in WayHome.Base.entries) {
                    WayHome.valleyStations(b, resort).firstOrNull()?.let { add(Choice("Talstation ${b.title}", it, "Talstation")) }
                }
            }
            for (h in c.places.filter { it.kind == ResortPlace.Kind.HUT && it.name != null }.sortedBy { it.title }) add(Choice(h.title, h.point, "Hütte"))
        }
    }
    fun pick(ch: Choice) {
        val zone = ZoneId.of("Europe/Vienna")
        val at = time?.let { t ->
            val today = Instant.now().atZone(zone).toLocalDate()
            var d = today.atTime(t).atZone(zone)
            if (d.toInstant().isBefore(Instant.now().minusSeconds(1800))) d = d.plusDays(1)
            d.toEpochSecond().toDouble()
        }
        c.crewLive.setMeetingPoint(ch.point, ch.title, at)
        onDismiss()
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onDismiss) { Text("Abbrechen") } },
        title = { Text("Treffpunkt wählen") },
        text = {
            Column(Modifier.heightIn(max = 460.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Text("Uhrzeit (freiwillig)", style = AppText.eyebrow, color = AppColors.textSecondary)
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                    val now = LocalTime.now(ZoneId.of("Europe/Vienna"))
                    val options = listOf<LocalTime?>(null) + (1..4).map { now.plusMinutes(30L * it).withMinute(if (now.plusMinutes(30L * it).minute < 30) 0 else 30) }.distinct()
                    for (o in options) {
                        val label = o?.let { "%02d:%02d".format(it.hour, it.minute) } ?: "Keine"
                        val selected = o == time
                        Text(label, Modifier.clickable { time = o }.padding(6.dp), fontSize = 14.sp,
                            fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
                            color = if (selected) AppColors.cobalt else AppColors.textSecondary)
                    }
                }
                HorizontalDivider(color = AppColors.stroke)
                if (choices.isEmpty()) Text("Kein Standort und keine Hütten bekannt.", color = AppColors.textSecondary)
                for (ch in choices) {
                    Row(Modifier.fillMaxWidth().clickable { pick(ch) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(ch.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                            Text(ch.detail, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                        }
                        androidx.compose.material3.Icon(if (ch.title == "Bei mir") Icons.Filled.MyLocation else Icons.Filled.Flag, null, tint = AppColors.textTertiary)
                    }
                }
            }
        },
    )
}

/** Hinweise aus der Crew für „Heute“: ein Freund antwortet nicht nach einem Sturz. */
@Composable
fun crewFallNotes(): List<@Composable () -> Unit> {
    val c = LocalContext.current.container
    val live by c.crewLive.state.collectAsState()
    if (!live.isMember) return emptyList()
    return live.friends.mapNotNull { f ->
        val t = f.fallTime(live.clock) ?: return@mapNotNull null
        @Composable {
            Banner("${f.name} hat um ${Format.time(t)} abrupt angehalten und antwortet nicht. Ruf kurz an.", AppColors.danger, Icons.Filled.Warning) {
                f.shownPosition(live.clock)?.let { c.router.guide(NavigationService.Goal.Point(it.point, f.name)) }
            }
        }
    }
}

/** Der Treffpunkt der Crew als Hinweis; Antippen führt hin. */
@Composable
fun meetingPointNote(): (@Composable () -> Unit)? {
    val c = LocalContext.current.container
    val live by c.crewLive.state.collectAsState()
    val m = live.meetingPoint?.takeIf { live.isMember } ?: return null
    val text = "Treffpunkt: ${m.title.ifBlank { "Treffpunkt" }}" + (m.at?.let { " um ${Format.time(it)}" } ?: "") + " · hinführen"
    return {
        Banner(text, AppColors.accentText, Icons.Filled.Schedule) {
            m.point?.let { c.router.guide(NavigationService.Goal.Point(it, m.title.ifBlank { "Treffpunkt" })) }
        }
    }
}
