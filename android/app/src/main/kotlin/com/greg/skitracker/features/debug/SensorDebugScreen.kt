package com.greg.skitracker.features.debug

import com.greg.skitracker.core.power.SensorPlan
import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorManager
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.core.sensors.SensorHub
import com.greg.skitracker.core.sensors.SensorSnapshot
import com.greg.skitracker.core.tracking.AltitudeSource
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.rememberPageScroll
import com.greg.skitracker.designsystem.title
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

private val clock = DateTimeFormatter.ofPattern("HH:mm:ss")

/**
 * „Sensoren live“ (wie `SensorInspectorView.swift`): alle wichtigen Sensordaten, nach Sensor gruppiert.
 * Läuft eine Aufzeichnung, zeigt sie deren Sensoren; sonst misst sie selbst, solange sie sichtbar ist.
 */
@Composable
fun SensorDebugScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val live by c.tracking.live.collectAsState()
    val usesRecording = live.isRecording
    var own by remember { mutableStateOf(SensorSnapshot()) }
    var ownNames by remember { mutableStateOf(emptyList<String>()) }
    var running by remember { mutableStateOf(false) }

    LaunchedEffect(usesRecording) {
        if (usesRecording) return@LaunchedEffect
        val sources = c.makeLiveSources(LocationConfiguration.precise, motion = SensorPlan.MotionLevel.BASIC)
        ownNames = sources.map { it.name + if (it.isAvailable) "" else " (nicht verfügbar)" }
        val working = SensorSnapshot()
        var lastPublish = 0L
        running = true
        try {
            SensorHub(sources).events().collect { e ->
                working.record(e)
                val now = System.currentTimeMillis()
                if (now - lastPublish > 100) { own = working.snapshot(); lastPublish = now }
            }
        } finally {
            running = false
        }
    }

    val snap = if (usesRecording) live.sensors else own
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Sensoren live", onBack = { nav.pop() })
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(horizontal = Spacing.l, vertical = Spacing.s),
            verticalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            AppCard {
                Row {
                    Text("Quelle", color = AppColors.textPrimary, modifier = Modifier.weight(1f))
                    Text(
                        if (usesRecording) "Aufzeichnung" else if (running) "Eigene Messung" else "Gestoppt",
                        color = if (usesRecording || running) AppColors.success else AppColors.textSecondary,
                    )
                }
                Text(if (usesRecording) live.sourceName else ownNames.joinToString(", "), style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
                Grid(
                    "Ereignisse" to "${snap.eventCount}",
                    "Laufzeit" to Format.duration(span(snap)),
                    "Zuletzt" to (snap.lastEvent?.let { clockText(it) } ?: "–"),
                )
                Footnote(
                    if (usesRecording) "Zeigt die Sensoren der laufenden Aufzeichnung, so wie die Auswertung sie bekommt (ungefiltert)."
                    else "Keine Aufzeichnung aktiv: Die Ansicht misst selbst, solange sie offen ist.",
                )
            }
            val r = snap.location
            AppCard {
                SectionTitle("GPS")
                Grid(
                    "Breite" to (r?.let { coord(it.coordinate.latitude) } ?: "–"),
                    "Länge" to (r?.let { coord(it.coordinate.longitude) } ?: "–"),
                    "Höhe GPS" to Format.altitude(r?.altitude),
                    "Kurs" to (r?.course?.let { "${Math.round(it)}°" } ?: "–"),
                    "Doppler" to Format.speed(r?.speed),
                    "± Tempo" to Format.speed(r?.speedAccuracy),
                )
                Grid(
                    "± Horizontal" to (r?.let { meters(it.horizontalAccuracy) } ?: "–"),
                    "± Vertikal" to (r?.verticalAccuracy?.let { meters(it) } ?: "–"),
                    "Rate" to rate(snap.locationInterval),
                    "Alter" to seconds(snap.locationAge),
                    "Messungen" to "${snap.locationCount}",
                    highlight = r?.let { accuracyColor(it.horizontalAccuracy) },
                )
            }
            val a = snap.altitude
            AppCard {
                SectionTitle("Barometer")
                Grid(
                    "Relativ" to (a?.let { String.format(Locale.GERMANY, "%+.1f m", it.relativeAltitude) } ?: "–"),
                    "Luftdruck" to (a?.pressure?.let { String.format(Locale.GERMANY, "%.1f hPa", it * 10) } ?: "–"),
                    "Steigrate" to (snap.verticalSpeed?.let { String.format(Locale.GERMANY, "%+.2f m/s", it) } ?: "–"),
                    "Rate" to rate(snap.altitudeInterval),
                    "Alter" to seconds(snap.altitudeAge),
                    "Messungen" to "${snap.altitudeCount}",
                )
                if (snap.altitudeCount == 0) Footnote(if (hasSensor(context, Sensor.TYPE_PRESSURE)) "Noch keine Werte." else "Dieses Gerät hat kein Barometer.")
            }
            val v = snap.vertical
            AppCard {
                SectionTitle("Höhe für die Auswertung")
                Grid(
                    "Quelle" to (v.mode?.let(::sourceName) ?: "–"),
                    "k Barometer/GPS" to (v.lastCheck?.let { Format.decimal(it.slope, 2) } ?: "–"),
                    "Restfehler" to (v.lastCheck?.let { Format.decimal(it.residualRMS, 1) + " m" } ?: "–"),
                    "Höhe" to Format.altitude(v.altitude),
                    highlight = if (v.mode == AltitudeSource.GPS) AppColors.lift else null,
                )
                Footnote(
                    if (snap.altitudeCount == 0) "Ohne Barometer kommt die Höhe aus dem GPS."
                    else "k ≈ 1: Das Barometer folgt dem GPS. Unter 0,4 reagiert es nicht (z. B. dichte Tasche), dann kommt die Höhe aus dem GPS. Geprüft wird erst ab 8 m Höhenänderung. Hat es in der letzten Aufnahme nicht reagiert, beginnt die nächste gleich mit GPS.",
                )
            }
            val m = snap.motion
            AppCard {
                SectionTitle("Beschleunigung + Gyroskop")
                Grid(
                    "Stoß (1 s)" to (m?.let { g(it.peakAcceleration) } ?: "–"),
                    "Stärkster Stoß" to (if (snap.motionCount > 0) g(snap.maxPeakAcceleration) else "–"),
                    "Vibration" to (m?.let { g(it.vibration) } ?: "–"),
                    "Drehrate" to (m?.let { String.format(Locale.GERMANY, "%.0f °/s", Math.toDegrees(it.rotation)) } ?: "–"),
                    "Messungen" to "${snap.motionCount}",
                )
                Footnote(
                    if (snap.motionCount == 0) "Laufen bei der Aufzeichnung nur mit Technik-Analyse oder im Profil „Präzise“."
                    else "Je Sekunde verdichtet. Ab etwa 1,5 g bestätigt ein Stoß den Sturz-Hinweis.",
                )
            }
            if (usesRecording) {
                val mt = live.metrics
                val config = live.locationConfiguration
                AppCard {
                    SectionTitle("Aufzeichnung")
                    Grid(
                        "Tempo gefiltert" to Format.speed(mt.currentSpeed),
                        "Höhe fusioniert" to Format.altitude(mt.currentAltitude),
                        "Punkte" to "${mt.pointCount}",
                        "Verworfen" to "${mt.rejectedCount}",
                        "Abschnitt" to (live.currentActivity?.title ?: "–"),
                        "Abschnitte" to "${live.segments.size}",
                    )
                    Grid(
                        "Zustand" to live.powerState.title,
                        "GPS-Genauigkeit" to config.accuracy.title,
                        "Punkt alle" to (if (config.distanceFilter == 0.0) "jede Messung" else meters(config.distanceFilter)),
                    )
                }
            }
            DeviceCard(context)
        }
    }
}

/** Gerät und Berechtigungen; alle 5 s neu gelesen. */
@Composable
private fun DeviceCard(context: Context) {
    val tick by produceState(0) { while (true) { delay(5000); value++ } }
    val battery = remember(tick) {
        ContextCompat.registerReceiver(context, null, IntentFilter(Intent.ACTION_BATTERY_CHANGED), ContextCompat.RECEIVER_NOT_EXPORTED)
    }
    val level = battery?.let { b ->
        val l = b.getIntExtra(BatteryManager.EXTRA_LEVEL, -1); val s = b.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        if (l >= 0 && s > 0) "${l * 100 / s} %" else null
    } ?: "–"
    val charging = (battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
    val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
    val thermal = when (pm.currentThermalStatus) {
        PowerManager.THERMAL_STATUS_NONE -> "Normal"
        PowerManager.THERMAL_STATUS_LIGHT, PowerManager.THERMAL_STATUS_MODERATE -> "Warm"
        PowerManager.THERMAL_STATUS_SEVERE -> "Heiß"
        else -> "Kritisch"
    }
    fun perm(p: String) = ContextCompat.checkSelfPermission(context, p) == PackageManager.PERMISSION_GRANTED
    val location = when {
        perm(Manifest.permission.ACCESS_BACKGROUND_LOCATION) -> "Immer"
        perm(Manifest.permission.ACCESS_FINE_LOCATION) -> "Bei Nutzung"
        perm(Manifest.permission.ACCESS_COARSE_LOCATION) -> "Ungefähr"
        else -> "Nicht erlaubt"
    }
    AppCard {
        SectionTitle("System")
        Grid(
            "Akku" to level + if (charging) " (lädt)" else "",
            "Stromsparen" to if (pm.isPowerSaveMode) "An" else "Aus",
            "Temperatur" to thermal,
            "Android" to "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            "Gerät" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "Standort" to location,
            "Genau" to if (perm(Manifest.permission.ACCESS_FINE_LOCATION)) "Ja" else "Nein",
            "Barometer" to if (hasSensor(context, Sensor.TYPE_PRESSURE)) "Ja" else "Nein",
            "Gyroskop" to if (hasSensor(context, Sensor.TYPE_GYROSCOPE)) "Ja" else "Nein",
        )
    }
}

private fun sourceName(s: AltitudeSource) = when (s) {
    AltitudeSource.BAROMETER -> "Barometer"
    AltitudeSource.GPS -> "GPS"
}

@Composable
private fun Grid(vararg items: Pair<String, String>, highlight: Color? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        items.toList().chunked(3).forEachIndexed { row, chunk ->
            Row(Modifier.fillMaxWidth()) {
                chunk.forEachIndexed { i, (label, value) ->
                    Column(Modifier.weight(1f)) {
                        Text(
                            value, style = MaterialTheme.typography.titleSmall, maxLines = 1,
                            color = if (row == 0 && i == 0 && highlight != null) highlight else AppColors.textPrimary,
                        )
                        Text(label, style = MaterialTheme.typography.labelSmall, color = AppColors.textSecondary)
                    }
                }
                repeat(3 - chunk.size) { Column(Modifier.weight(1f)) {} }
            }
        }
    }
}

@Composable
private fun Footnote(text: String) = Text(text, style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary)

private fun hasSensor(context: Context, type: Int) =
    (context.getSystemService(Context.SENSOR_SERVICE) as SensorManager).getDefaultSensor(type) != null

private fun span(s: SensorSnapshot): Double = s.firstEvent?.let { a -> s.lastEvent?.let { b -> b - a } } ?: 0.0
private fun clockText(t: Double) = clock.format(Instant.ofEpochMilli((t * 1000).toLong()).atZone(ZoneId.systemDefault()))
private fun g(v: Double) = String.format(Locale.GERMANY, "%.2f g", v)
private fun coord(v: Double) = String.format(Locale.GERMANY, "%.6f°", v)
private fun meters(v: Double) = String.format(Locale.GERMANY, if (v < 10) "%.1f m" else "%.0f m", v)
private fun seconds(v: Double?) = v?.let { String.format(Locale.GERMANY, "%.1f s", it) } ?: "–"
private fun rate(interval: Double?) = SensorSnapshot.rate(interval)?.let { String.format(Locale.GERMANY, "%.1f Hz", it) } ?: "–"
private fun accuracyColor(a: Double) = if (a <= 10) AppColors.success else if (a <= 30) AppColors.warning else AppColors.danger
