package com.greg.skitracker.features.debug

import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppVersion
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.replay.ReplayCheck
import com.greg.skitracker.core.replay.ReplayLog
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private data class CheckResult(
    val baro: ReplayCheck.Outcome = ReplayCheck.Outcome(),
    val gps: ReplayCheck.Outcome = ReplayCheck.Outcome(),
    val problems: List<String> = emptyList(),
    val expected: ReplayLog.Expected? = null,
    val error: String? = null,
) {
    val state: String get() = error ?: if (expected == null) "ohne Sollwerte" else if (problems.isEmpty()) "ok" else problems.joinToString("; ")
    val isGood: Boolean get() = error == null && problems.isEmpty()
}

/**
 * Entwickler (wie iOS 4.50, `ReplayCheckView.swift`): alle Replays (mitgelieferte und eigene Rohdaten) durch die echte Auswertung
 * schicken, mit und ohne Barometer. Gespeichert wird nichts.
 */
@Composable
fun ReplayCheckScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val scope = rememberCoroutineScope()
    val live by c.tracking.live.collectAsState()
    val items = remember { c.assets.replays() }
    val results = remember { mutableStateMapOf<String, CheckResult>() }
    var running by remember { mutableStateOf<String?>(null) }

    fun check() {
        results.clear()
        running = items.firstOrNull()?.name ?: return
        scope.launch {
            val checker = ReplayCheck(c.store.analyzer)
            for (item in items) {
                running = item.name
                results[item.name] = withContext(Dispatchers.Default) {
                    runCatching {
                        val log = c.assets.loadReplay(item)
                        val baro = checker.run(log, true); val gps = checker.run(log, false)
                        val problems = log.header.expected?.let { e ->
                            val p = checker.problems(baro, e)
                            p + checker.problems(gps, e).filter { it !in p }.map { "Nur GPS: $it" }
                        } ?: emptyList()
                        CheckResult(baro, gps, problems, log.header.expected)
                    }.getOrElse { CheckResult(error = it.message ?: "Fehler") }
                }
            }
            running = null
        }
    }

    fun report(): String {
        fun line(o: ReplayCheck.Outcome) = "${o.runs} Abfahrten (${o.matchedRuns} mit Piste), ${o.lifts} Lifte, ${o.distance.toInt()} m, ${o.descent.toInt()} hm, ${Format.speed(o.maxSpeed)}"
        return "Skitracker ${AppVersion.display}\n" + items.mapNotNull { item ->
            results[item.name]?.let { r -> "\n${item.displayName}: ${r.state}" + if (r.error == null) "\n  Barometer: ${line(r.baro)}\n  nur GPS:   ${line(r.gps)}" else "" }
        }.joinToString("\n")
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Auswertung prüfen", onBack = { nav.pop() }) {
            if (running == null && results.isNotEmpty()) IconButton(onClick = {
                val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_TEXT, report()) }
                context.startActivity(Intent.createChooser(send, "Bericht teilen"))
            }) { Icon(Icons.Filled.Share, "Bericht teilen", tint = AppColors.accentText) }
        }
        LazyColumn(Modifier.fillMaxSize().padding(horizontal = Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            item {
                AppCard {
                    val bad = results.values.count { !it.isGood }
                    Text(when {
                        live.isRecording -> "Geht erst nach dem Skitag, das Rechnen kostet Akku."
                        running != null || results.isEmpty() -> "Schickt jedes Replay durch die echte Auswertung und vergleicht mit den Sollwerten. Gespeichert wird nichts."
                        bad == 0 -> "Alles in Ordnung."
                        else -> "$bad von ${results.size} weichen ab."
                    }, fontSize = 15.sp, color = AppColors.textSecondary)
                    PrimaryButton(if (running == null) "Alle prüfen" else "Rechnet ${results.size + 1} von ${items.size} …", Modifier.fillMaxWidth(),
                        enabled = running == null && items.isNotEmpty() && !live.isRecording) { check() }
                }
            }
            items(items) { item ->
                val r = results[item.name]
                AppCard {
                    Row {
                        Text(item.displayName, Modifier.weight(1f), style = AppText.title, color = AppColors.textPrimary)
                        Text(when { running == item.name -> "…"; r == null -> ""; !r.isGood -> "⚠"; r.expected == null -> "–"; else -> "✓" },
                            fontSize = 17.sp, fontWeight = FontWeight.Bold, color = if (r?.isGood == false) AppColors.danger else AppColors.success)
                    }
                    if (r == null) Text(if (item.isBundled) "Mitgeliefert" else "Eigene Rohdaten", fontSize = 13.sp, color = AppColors.textSecondary)
                    else if (r.error != null) Text(r.error, fontSize = 13.sp, color = AppColors.danger)
                    else {
                        for (p in r.problems) Text(p, fontSize = 13.sp, color = AppColors.danger)
                        @Composable fun Value(title: String, detail: String? = null, value: (ReplayCheck.Outcome) -> String) {
                            val a = value(r.baro); val b = value(r.gps)
                            Row(Modifier.fillMaxWidth()) {
                                Text(title, Modifier.weight(1f), fontSize = 14.sp, color = AppColors.textSecondary)
                                Text(a + (detail?.let { " ($it)" } ?: if (a == b) "" else " (nur GPS: $b)"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                            }
                        }
                        Value("Abfahrten") { "${it.runs}" }
                        Value("Liftfahrten") { "${it.lifts}" }
                        Value("Abfahrten mit Piste") { "${it.matchedRuns}" }
                        Value("Bergab") { Format.altitude(it.descent) }
                        Value("Strecke", r.expected?.let { ReplayCheck.percent(r.baro.distance / maxOf(it.distance, 1.0) - 1) + " zum Soll" }) { Format.distance(it.distance) }
                        Value("Höchsttempo", r.expected?.let { "Soll " + Format.speed(it.maxSpeed) }) { Format.speed(it.maxSpeed) }
                        Value("Punkte", "${r.baro.rejected} verworfen") { "${it.points}" }
                        Value("Rechenzeit", Format.decimal(r.baro.seconds, 2) + " s") { "" }
                    }
                }
            }
        }
    }
}
