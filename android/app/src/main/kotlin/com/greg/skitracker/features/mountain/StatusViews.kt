package com.greg.skitracker.features.mountain

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.DirectionsWalk
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.OpenInBrowser
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.container
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.status.AvalancheBulletin
import com.greg.skitracker.core.status.ResortStatus
import com.greg.skitracker.core.sun.SunService
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.map.rememberMyLocation
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Texte rund um den Stand (wie `StatusText` auf iOS). */
object StatusText {
    private val dayFormat = DateTimeFormatter.ofPattern("d. MMM", Locale.forLanguageTag("de-AT"))

    /** Heute nur die Uhrzeit, sonst mit Datum. */
    fun asOf(t: Double, now: Double = System.currentTimeMillis() / 1000.0): String {
        val d = Instant.ofEpochSecond(t.toLong()).atZone(SunService.ZONE)
        val today = Instant.ofEpochSecond(now.toLong()).atZone(SunService.ZONE).toLocalDate()
        val clock = "%02d:%02d".format(d.hour, d.minute)
        return if (d.toLocalDate() == today) "Stand $clock Uhr" else "Stand ${dayFormat.format(d)}, $clock Uhr"
    }

    /** Minuten ab Mitternacht als Uhrzeit. */
    fun clock(minutes: Int) = "%02d:%02d".format(minutes / 60, minutes % 60)

    fun clockOf(t: Double): String = Instant.ofEpochSecond(t.toLong()).atZone(SunService.ZONE).let { "%02d:%02d".format(it.hour, it.minute) }

    fun title(state: ResortStatus.State) = when (state) {
        ResortStatus.State.OPEN -> "offen"
        ResortStatus.State.CLOSED -> "geschlossen"
        ResortStatus.State.PARTLY -> "teilweise offen"
    }

    /** „Lift A1“ oder „Piste 14a“ ohne Namen aus dem Paket. */
    fun shortName(key: String): String {
        val number = key.substringAfter(':')
        return if (key.startsWith("lift:")) "Lift $number" else "Piste $number"
    }
}

/** „44 von 46 Liften offen“ mit Stand; antippen zeigt, was zu ist. */
@Composable
fun ResortStatusCard(resort: Resort) {
    val c = LocalContext.current.container
    val service = c.resortStatus
    val status by service.status.collectAsState()
    val loading by service.loading.collectAsState()
    var showClosed by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { service.refresh() }
    val s = status
    if (s == null) {
        AppCard(padding = Spacing.m) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                if (loading) CircularProgressIndicator(Modifier.size(16.dp), color = AppColors.cobalt, strokeWidth = 2.dp)
                Text(
                    if (service.failed && !loading) "Offene Lifte und Pisten sind gerade nicht abrufbar." else "Offene Lifte und Pisten werden geladen …",
                    fontSize = 14.sp, color = AppColors.textSecondary,
                )
            }
        }
        return
    }
    val fresh = s.isFresh(System.currentTimeMillis() / 1000.0)
    Box(Modifier.alpha(if (fresh) 1f else 0.65f)) {
        AppCard(fill = AppColors.cobalt, onClick = { showClosed = true }) {
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
                    Count(s.openLifts, s.lifts.size, "Lifte offen", Modifier.weight(1f))
                    Box(Modifier.width(1.5.dp).height(44.dp).background(AppColors.onAccent.copy(alpha = 0.4f)))
                    Count(s.openPistes, s.pistes.size, "Pisten offen", Modifier.weight(1f))
                    Icon(Icons.Filled.ChevronRight, null, tint = AppColors.onAccent)
                }
                Text(
                    StatusText.asOf(s.asOf) + " · " + ResortStatus.SOURCE + if (fresh) "" else " · nicht mehr aktuell",
                    fontSize = 12.sp, color = AppColors.onAccent,
                )
            }
        }
    }
    if (showClosed) ClosedListDialog(resort, s) { showClosed = false }
}

@Composable
private fun Count(open: Int, total: Int, title: String, modifier: Modifier) {
    Column(modifier) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("$open", style = AppText.metric, color = AppColors.onAccent)
            Text("von $total", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.onAccent, modifier = Modifier.padding(bottom = 4.dp))
        }
        Text(title, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.onAccent, maxLines = 1)
    }
}

/** Was zu ist, und die Betriebszeiten. */
@Composable
private fun ClosedListDialog(resort: Resort, s: ResortStatus, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val closed = s.closedGroups
    fun title(key: String) = resort.titleForGroup(key).takeIf { it.isNotBlank() && it != key } ?: StatusText.shortName(key)
    fun sorted(keys: Collection<String>) = keys.sortedWith { a, b -> com.greg.skitracker.core.analysis.PisteCollection.naturalCompare(a, b) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Heute geschlossen") },
        text = {
            androidx.compose.foundation.lazy.LazyColumn(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                fun section(header: String, keys: List<String>, empty: String) {
                    item { Text(header, style = AppText.eyebrow, color = AppColors.textSecondary, modifier = Modifier.padding(top = Spacing.s)) }
                    if (keys.isEmpty() && empty.isNotEmpty()) item { Text(empty, fontSize = 14.sp, color = AppColors.textSecondary) }
                    for (k in keys) item {
                        Row {
                            Text(title(k), Modifier.weight(1f), fontSize = 14.sp, color = AppColors.textPrimary)
                            s.lifts[k]?.hours?.let { Text("${StatusText.clock(it.opens)}–${StatusText.clock(it.closes)}", fontSize = 13.sp, color = AppColors.textSecondary) }
                        }
                    }
                }
                section("Geschlossene Lifte", sorted(s.lifts.keys.filter { it in closed }), "Alle Lifte sind offen.")
                section("Geschlossene Pisten", sorted(s.pistes.keys.filter { it in closed }), "Alle Pisten sind offen.")
                val partly = sorted(s.pistes.filterValues { it == ResortStatus.State.PARTLY }.keys)
                if (partly.isNotEmpty()) section("Teilweise offen", partly, "")
                item { Text("Betriebszeiten der offenen Lifte", style = AppText.eyebrow, color = AppColors.textSecondary, modifier = Modifier.padding(top = Spacing.s)) }
                // Gleiche Zeiten zusammen; sonst stünde vierzigmal fast dasselbe untereinander.
                val hours = sorted(s.lifts.filter { it.value.isOpen && resort.liftForGroup(it.key) != null }.keys)
                    .groupBy { k -> s.lifts[k]?.hours?.let { "${StatusText.clock(it.opens)}–${StatusText.clock(it.closes)}" } ?: "Ohne Zeitangabe" }
                for ((time, lifts) in hours.toSortedMap()) item {
                    Column {
                        Text(time, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                        Text(lifts.joinToString(", ") { title(it) }, fontSize = 14.sp, color = AppColors.textSecondary)
                    }
                }
                item {
                    Text(
                        "${StatusText.asOf(s.asOf)}. Angaben von ischgl.com ohne Gewähr. Bei Wind schließen Lifte auch kurzfristig; am Berg gelten die Anzeigen vor Ort.",
                        fontSize = 12.sp, color = AppColors.textTertiary, modifier = Modifier.padding(top = Spacing.s),
                    )
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Fertig") } },
        dismissButton = {
            TextButton(onClick = { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(ResortStatus.PAGE))) }) {
                Icon(Icons.Filled.OpenInBrowser, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text("ischgl.com")
            }
        },
    )
}

/** Lawinenstufe mit Quelle (CC BY 4.0). */
@Composable
fun AvalancheRow() {
    val c = LocalContext.current.container
    val context = LocalContext.current
    val avalanche by c.resortStatus.avalanche.collectAsState()
    val b = avalanche?.takeIf { it.isValid(System.currentTimeMillis() / 1000.0) } ?: return
    val level = b.highest ?: return
    AppCard(padding = Spacing.m, onClick = { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AvalancheBulletin.PAGE))) }) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Box(Modifier.size(40.dp).background(levelColor(level), CircleShape).border(1.5.dp, AppColors.outline, CircleShape), contentAlignment = Alignment.Center) {
                Text("${level.value}", fontSize = 18.sp, fontWeight = FontWeight.ExtraBold, color = if (level.value >= 3) AppColors.surface else AppColors.ink)
            }
            Column(Modifier.weight(1f)) {
                Text("Lawinen: ${b.text}", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text("Wichtig für Skirouten und abseits der Pisten. ${b.region}, ${AvalancheBulletin.ATTRIBUTION}", fontSize = 12.sp, color = AppColors.textSecondary)
            }
            Icon(Icons.Filled.OpenInBrowser, null, tint = AppColors.textTertiary, modifier = Modifier.size(16.dp))
        }
    }
}

private fun levelColor(level: AvalancheBulletin.Level) = when (level) {
    AvalancheBulletin.Level.LOW -> androidx.compose.ui.graphics.Color(0xFFCCFF66)
    AvalancheBulletin.Level.MODERATE -> androidx.compose.ui.graphics.Color(0xFFFFFF00)
    AvalancheBulletin.Level.CONSIDERABLE -> androidx.compose.ui.graphics.Color(0xFFFF9900)
    AvalancheBulletin.Level.HIGH -> androidx.compose.ui.graphics.Color(0xFFFF0000)
    AvalancheBulletin.Level.VERY_HIGH -> androidx.compose.ui.graphics.Color(0xFF000000)
}

/** „Spätestens 15:20 los nach Ischgl“ mit Knopf in die Navi; nichts, wenn man nicht im Gebiet ist. */
@Composable
fun WayHomeRow() {
    val context = LocalContext.current
    val c = context.container
    val state by c.wayHome.state.collectAsState()
    val me = rememberMyLocation(context)
    val scope = rememberCoroutineScope()
    var starting by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(me) { c.updateWayHome(me) }
    val info = state.info
    if (info == null && !state.isStranded) return
    AppCard(padding = Spacing.m) {
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Box(Modifier.size(40.dp).background(AppColors.gradient(AppColors.cobalt), CircleShape), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Home, null, tint = AppColors.onAccent, modifier = Modifier.size(20.dp))
                }
                Column(Modifier.weight(1f)) {
                    if (info != null) {
                        val left = info.remaining(System.currentTimeMillis() / 1000.0)
                        val title = when {
                            info.lift == null -> "Heimweg nach ${info.base.title} ohne Lift möglich"
                            left < 0 -> "Sofort los nach ${info.base.title}"
                            else -> "Spätestens ${StatusText.clockOf(info.latest)} los nach ${info.base.title}"
                        }
                        val source = if (info.isLive) "Betriebszeiten von heute" else "übliche Betriebszeiten"
                        val detail = info.lift?.let { "Sonst schließt $it. Mit Reserve gerechnet, $source." } ?: "Pisten bis etwa 17 Uhr, danach wird präpariert."
                        Text(title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = if (info.lift != null && left < 30 * 60) AppColors.danger else AppColors.textPrimary)
                        Text(detail, fontSize = 12.sp, color = AppColors.textSecondary)
                    } else {
                        Text(
                            if (state.needsHarderPistes) "Nach ${c.wayHome.base.title} geht es von hier nur über schwarze Pisten oder Skirouten. In der Navi „Alle“ wählen."
                            else "Mit Ski und Lift geht es heute von hier nicht mehr nach ${c.wayHome.base.title}.",
                            fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.danger,
                        )
                    }
                }
                if (info != null && me != null) {
                    Box(
                        Modifier.size(44.dp).background(AppColors.marker, CircleShape).border(1.5.dp, AppColors.outline, CircleShape)
                            .then(Modifier.padding(0.dp)),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (starting) CircularProgressIndicator(Modifier.size(18.dp), color = AppColors.ink, strokeWidth = 2.dp)
                        else androidx.compose.material3.IconButton(onClick = {
                            starting = true; problem = null
                            scope.launch {
                                val ok = c.startWayHome(me)
                                starting = false
                                if (ok) c.router.tab = AppTab.Today else problem = "Kein Weg ins Tal gefunden."
                            }
                        }) { Icon(Icons.Filled.Navigation, "Heimweg nach ${info.base.title} starten", tint = AppColors.ink) }
                    }
                }
            }
            problem?.let { Text(it, fontSize = 12.sp, color = AppColors.textSecondary) }
        }
    }
}
