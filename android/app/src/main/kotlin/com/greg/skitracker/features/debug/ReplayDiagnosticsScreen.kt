package com.greg.skitracker.features.debug

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.power.SensorPlan
import com.greg.skitracker.core.replay.ReplaySensorSource
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.RawSensorStats
import com.greg.skitracker.core.sensors.SensorHub
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatGrid
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.designsystem.title
import com.greg.skitracker.infrastructure.AppAssets
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Stand eines laufenden Replays, zusammen mit den Werten veröffentlicht. */
private data class Position(val offset: Double, val progress: Float, val truth: String?)

/**
 * Entwickler (wie `SensorDebugView.swift`): Sensoren live ansehen oder einen Replay-Skitag durchspielen, ungefiltert. Gespeichert
 * wird nichts, eine laufende Aufzeichnung bleibt unberührt.
 */
@Composable
fun ReplayDiagnosticsScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val replays = remember { c.assets.replays() }
    var choice by remember { mutableStateOf<AppAssets.ReplayItem?>(null) }
    var choosing by remember { mutableStateOf(false) }
    // Tempo 0 heißt sofort.
    var speed by remember { mutableStateOf(60.0) }
    var running by remember { mutableStateOf(false) }
    var replay by remember { mutableStateOf<ReplaySensorSource?>(null) }
    var stats by remember { mutableStateOf(RawSensorStats()) }
    var position by remember { mutableStateOf<Position?>(null) }
    var names by remember { mutableStateOf(emptyList<String>()) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(speed) { replay?.speed = speed }
    LaunchedEffect(running) {
        if (!running) return@LaunchedEffect
        stats = RawSensorStats(); position = null; error = null
        try {
            // Neben dem Hauptthread: „Sofort“ schickt Zehntausende Werte ohne Pause.
            withContext(Dispatchers.Default) {
                val source = choice?.let { ReplaySensorSource(c.assets.loadReplay(it), speed) }
                replay = source
                val sources = source?.let { listOf(it) } ?: c.makeLiveSources(LocationConfiguration.precise, SensorPlan.MotionLevel.BASIC)
                names = sources.map { it.name + if (it.isAvailable) "" else " (nicht verfügbar)" }
                var working = RawSensorStats()
                fun publish() {
                    stats = working
                    position = source?.let { Position(it.currentOffset.value, it.progress.toFloat(), it.currentTruth?.title) }
                }
                var last = 0L
                SensorHub(sources).events().collect { event ->
                    working += event
                    val now = System.currentTimeMillis()
                    if (now - last > 100) { last = now; publish() }
                }
                publish()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = e.message ?: "Das ging nicht."
        } finally {
            replay = null
        }
        running = false
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Replay-Diagnose", onBack = { nav.pop() })
        PageScroll(spacing = Spacing.m) {
            Column {
                SecondaryButton(choice?.let { "Replay: ${it.displayName}" } ?: "Live-Sensoren") { if (!running) choosing = true }
                DropdownMenu(choosing, { choosing = false }) {
                    DropdownMenuItem({ Text("Live-Sensoren") }, { choice = null; choosing = false })
                    for (item in replays) DropdownMenuItem({ Text("Replay: ${item.displayName}") }, { choice = item; choosing = false })
                }
            }
            if (choice != null) GroupPicker(speed, listOf(1.0 to "1×", 10.0 to "10×", 60.0 to "60×", 300.0 to "300×", 0.0 to "Sofort"), { speed = it })
            PrimaryButton(if (running) "Stoppen" else "Starten", icon = if (running) Icons.Filled.Stop else Icons.Filled.PlayArrow) { running = !running }
            error?.let { Banner(it, AppColors.danger) }
            if (names.isNotEmpty()) Text(names.joinToString(", "), fontSize = 12.sp, color = AppColors.textSecondary)
            position?.let { p ->
                AppCard {
                    LinearProgressIndicator({ p.progress }, Modifier.fillMaxWidth(), color = AppColors.cobalt, trackColor = AppColors.cobaltSoft)
                    ValueRow("Position im Tag", Format.timer(p.offset))
                    p.truth?.let { ValueRow("Soll-Abschnitt", it) }
                }
            }
            SectionTitle("Werte (ungefiltert)")
            val l = stats.lastLocation
            AppCard {
                SectionTitle("Tempo & Strecke")
                StatGrid(listOf("Tempo" to Format.speed(l?.speed), "Höchsttempo" to Format.speed(stats.maxSpeed),
                    "Strecke" to Format.distance(stats.distance), "Zeit" to Format.duration(stats.elapsed)), columns = 2)
            }
            AppCard {
                SectionTitle("Höhe")
                StatGrid(listOf("GPS-Höhe" to Format.altitude(l?.altitude), "Barometer" to Format.altitude(stats.lastAltitude?.relativeAltitude),
                    "Bergab" to Format.altitude(stats.descent), "Bergauf" to Format.altitude(stats.ascent)), columns = 2)
                if (stats.altitudeCount == 0) Text("Bergab und bergauf zählen hier nur mit Barometer.", fontSize = 12.sp, color = AppColors.textSecondary)
            }
            AppCard {
                SectionTitle("Sensoren")
                StatGrid(listOf("GPS-Genauigkeit" to (l?.let { Format.distance(it.horizontalAccuracy) } ?: "–"), "GPS-Punkte" to "${stats.locationCount}",
                    "Barometer" to "${stats.altitudeCount}", "Bewegung" to "${stats.motionCount}"), columns = 2)
            }
        }
    }
}
