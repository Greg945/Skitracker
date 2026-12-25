package com.greg.skitracker.features.debug

import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppVersion
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.SegmentComparison
import com.greg.skitracker.core.tracking.SegmentTuning
import com.greg.skitracker.core.tracking.TrackPoint
import com.greg.skitracker.core.tracking.TrackingEngine
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.tracking.TrackingTuning
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SegmentTimeline
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.title
import com.greg.skitracker.infrastructure.AppAssets
import java.util.Locale
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

private sealed interface LabSource {
    val title: String

    data class Day(val day: DayRecord) : LabSource {
        override val title get() = Format.shortDay(day.startDate)
    }

    data class Replay(val item: AppAssets.ReplayItem) : LabSource {
        override val title get() = item.displayName
    }
}

/** Ein Regler. */
private class Parameter(
    val title: String, val range: ClosedFloatingPointRange<Double>, val step: Double, val unit: String,
    val get: (SegmentTuning) -> Double, val set: SegmentTuning.(Double) -> SegmentTuning,
) {
    fun text(v: Double) = String.format(Locale.GERMANY, if (step < 0.1) "%.2f" else if (step < 1) "%.1f" else "%.0f", v) + " " + unit
}

private val groups = listOf(
    "Abfahrt" to listOf(
        Parameter("Sinkrate ab", 0.0..1.0, 0.05, "m/s", { it.runSinkRate }) { copy(runSinkRate = it) },
        Parameter("Höhenmeter mindestens", 0.0..100.0, 5.0, "m", { it.minRunDescent }) { copy(minRunDescent = it) },
        Parameter("Spitze mindestens", 0.0..10.0, 0.5, "m/s", { it.minRunMaxSpeed }) { copy(minRunMaxSpeed = it) },
        Parameter("Ziehweg ab Tempo", 0.0..8.0, 0.1, "m/s", { it.flatRunSpeed }) { copy(flatRunSpeed = it) },
        Parameter("Halt überbrücken bis", 0.0..600.0, 15.0, "s", { it.maxRunInterruption }) { copy(maxRunInterruption = it) },
    ),
    "Lift" to listOf(
        Parameter("Steigrate ab", 0.0..1.0, 0.05, "m/s", { it.liftClimbRate }) { copy(liftClimbRate = it) },
        Parameter("Höhenmeter mindestens", 0.0..150.0, 2.0, "m", { it.minLiftAscent }) { copy(minLiftAscent = it) },
        Parameter("Dauer mindestens", 0.0..300.0, 10.0, "s", { it.minLiftDuration }) { copy(minLiftDuration = it) },
        Parameter("Tempo höchstens", 1.0..30.0, 1.0, "m/s", { it.maxLiftSpeed }) { copy(maxLiftSpeed = it) },
    ),
    "Allgemein" to listOf(
        Parameter("Fenster für die Steigrate", 2.0..30.0, 1.0, "s", { it.verticalWindow }) { copy(verticalWindow = it) },
        Parameter("Stehend unter", 0.0..3.0, 0.05, "m/s", { it.stationarySpeed }) { copy(stationarySpeed = it) },
        Parameter("Kürzester Abschnitt", 5.0..60.0, 5.0, "s", { it.minSegmentDuration }) { copy(minSegmentDuration = it) },
    ),
)

/**
 * Entwickler (wie iOS 4.61, `DetectionLabView.swift`): Schwellwerte der Erkennung an einem gespeicherten Tag oder Replay verändern
 * und sofort sehen, welche Fahrten dazukommen oder wegfallen. Gespeichert wird nichts, die App erkennt weiter mit den eingebauten Werten.
 */
@Composable
fun DetectionLabScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val sources = remember {
        c.store.days.value.filter { !it.isActive }.sortedByDescending { it.startDate }.take(30).map { LabSource.Day(it) } + c.assets.replays().map { LabSource.Replay(it) }
    }
    var source by remember { mutableStateOf(sources.firstOrNull()) }
    var choosing by remember { mutableStateOf(false) }
    var points by remember { mutableStateOf<List<TrackPoint>>(emptyList()) }
    // Eingebaute Werte für die Art dieses Tages (Ski oder Test beim Gehen)
    var standard by remember { mutableStateOf(SegmentTuning.standard) }
    var tuning by remember { mutableStateOf(SegmentTuning.standard) }
    var before by remember { mutableStateOf<List<Segment>>(emptyList()) }
    var after by remember { mutableStateOf<List<Segment>>(emptyList()) }
    var problem by remember { mutableStateOf<String?>(null) }

    suspend fun analyze(p: List<TrackPoint>, t: SegmentTuning) = withContext(Dispatchers.Default) {
        DayAnalyzer(t, c.store.analyzer.resortFor, c.store.analyzer.terrain).analyze(p).segments
    }

    LaunchedEffect(source) {
        val s = source ?: return@LaunchedEffect
        points = emptyList(); problem = null
        var mode = TrackingMode.SKI
        val loaded = withContext(Dispatchers.Default) {
            runCatching {
                when (s) {
                    is LabSource.Day -> { mode = s.day.mode; c.store.trimmedPoints(s.day) }
                    is LabSource.Replay -> {
                        val barometer = c.settings.source.value.usesBarometer
                        val engine = TrackingEngine(TrackingTuning.standard.let { it.copy(vertical = it.vertical.copy(usesBarometer = barometer)) })
                        for (entry in c.assets.loadReplay(s.item).entries) engine.process(entry.event)
                        engine.drainPoints()
                    }
                }
            }.getOrDefault(emptyList())
        }
        if (loaded.size < 2) { problem = "Hier sind keine Punkte gespeichert."; return@LaunchedEffect }
        val builtIn = mode.segmentTuning
        val segments = analyze(loaded, builtIn)
        // Verstellte Werte bleiben beim Wechsel des Tages, damit man sie an mehreren prüfen kann.
        if (tuning == standard) { tuning = builtIn; after = segments }
        standard = builtIn
        before = segments
        points = loaded
    }
    LaunchedEffect(tuning, points) {
        if (points.isEmpty()) return@LaunchedEffect
        delay(80)   // beim Ziehen nicht jeden Zwischenwert rechnen
        after = if (tuning == standard) before else analyze(points, tuning)
    }

    val old = remember(before) { DaySummary(before) }
    val new = remember(after) { DaySummary(after) }
    val changes = remember(before, after) { SegmentComparison.changes(before, after) }
    fun text(s: Segment) = "${Format.time(s.start)}–${Format.time(s.end)} ${s.kind.title}, ${Format.altitude(if (s.kind == SegmentKind.LIFT) s.ascent else s.descent)}"
    fun report(): String {
        val values = groups.flatMap { (group, list) ->
            list.filter { it.get(tuning) != it.get(standard) }.map { "$group, ${it.title}: ${it.text(it.get(tuning))} (eingebaut ${it.text(it.get(standard))})" }
        }
        return (listOf(
            "Skitracker ${AppVersion.display}, Erkennung ausprobiert", source?.title ?: "",
            "Abfahrten ${old.runs.size} → ${new.runs.size}, Liftfahrten ${old.lifts.size} → ${new.lifts.size}",
        ) + values.ifEmpty { listOf("Nur eingebaute Werte") } + changes.map { (if (it.isAdded) "+ " else "− ") + text(it.segment) }).joinToString("\n")
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Erkennung ausprobieren", onBack = { nav.pop() }) {
            if (points.isNotEmpty()) IconButton(onClick = {
                val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_TEXT, report()) }
                context.startActivity(Intent.createChooser(send, "Bericht teilen"))
            }) { Icon(Icons.Filled.Share, "Bericht teilen", tint = AppColors.accentText) }
        }
        PageScroll(Spacing.m) {
            AppCard {
                Box {
                    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable { choosing = true }, verticalAlignment = Alignment.CenterVertically) {
                        Text(source?.title ?: "Tag wählen", Modifier.weight(1f), style = AppText.headline, color = AppColors.textPrimary, maxLines = 1)
                        Icon(Icons.Filled.ArrowDropDown, null, tint = AppColors.accentText)
                    }
                    DropdownMenu(choosing, { choosing = false }) {
                        for (s in sources) DropdownMenuItem(text = { Text(s.title) }, onClick = { source = s; choosing = false })
                    }
                }
                Text("Hier wird nichts gespeichert. Die App erkennt weiter mit den eingebauten Werten.", fontSize = 13.sp, color = AppColors.textSecondary)
            }
            problem?.let { Banner(it, AppColors.danger) }
            if (points.isEmpty()) return@PageScroll
            AppCard {
                fun waiting(l: List<Segment>) = Format.duration(l.filter { it.kind == SegmentKind.QUEUE }.sumOf { it.duration })
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Value("Abfahrten", "${old.runs.size}", "${new.runs.size}", Modifier.weight(1f))
                    Value("Liftfahrten", "${old.lifts.size}", "${new.lifts.size}", Modifier.weight(1f))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Value("Bergab", Format.altitude(old.runs.sumOf { it.descent }), Format.altitude(new.runs.sumOf { it.descent }), Modifier.weight(1f))
                    Value("Anstehen", waiting(before), waiting(after), Modifier.weight(1f))
                }
                Text("Eingebaut", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                SegmentTimeline(before)
                Text("Mit deinen Werten", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                SegmentTimeline(after)
                if (changes.isEmpty()) Text("Gleiche Abfahrten und Lifte wie eingebaut.", fontSize = 13.sp, color = AppColors.textSecondary)
                for (change in changes) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    Icon(
                        if (change.isAdded) Icons.Filled.AddCircle else Icons.Filled.RemoveCircle, if (change.isAdded) "Neu" else "Fällt weg",
                        tint = if (change.isAdded) AppColors.success else AppColors.danger,
                    )
                    Text(text(change.segment), fontSize = 15.sp, color = AppColors.textPrimary)
                }
                if (tuning != standard) SecondaryButton("Eingebaute Werte", Modifier.fillMaxWidth()) { tuning = standard }
            }
            for ((group, list) in groups) AppCard {
                Text(group, style = AppText.headline, color = AppColors.textPrimary)
                for (p in list) ParameterSlider(p, p.get(tuning), p.get(standard)) { tuning = p.set(tuning, it) }
            }
        }
    }
}

@Composable
private fun Value(title: String, old: String, new: String, modifier: Modifier) {
    Column(modifier) {
        Text(title, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        Text(new, style = AppText.metricSmall, color = AppColors.textPrimary)
        if (old != new) Text("eingebaut $old", fontSize = 12.sp, color = AppColors.textTertiary)
    }
}

@Composable
private fun ParameterSlider(p: Parameter, value: Double, builtIn: Double, onChange: (Double) -> Unit) {
    Column(Modifier.padding(top = Spacing.xs)) {
        Row {
            Text(p.title, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            Text(p.text(value), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = if (value == builtIn) AppColors.textPrimary else AppColors.accentText)
        }
        Slider(
            value.toFloat(),
            // Auf den Schritt und dann auf Hundertstel gerundet, sonst gilt der Wert nie wieder als „eingebaut“.
            { onChange((((it / p.step).roundToInt() * p.step) * 100).roundToInt() / 100.0) },
            Modifier.semantics { contentDescription = "${p.title}, ${p.text(value)}" },
            valueRange = p.range.start.toFloat()..p.range.endInclusive.toFloat(),
            colors = SliderDefaults.colors(thumbColor = AppColors.cobalt, activeTrackColor = AppColors.cobalt),
        )
        if (value != builtIn) Text("eingebaut ${p.text(builtIn)}", fontSize = 12.sp, color = AppColors.textSecondary)
    }
}
