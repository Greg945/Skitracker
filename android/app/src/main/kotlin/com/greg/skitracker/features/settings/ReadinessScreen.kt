package com.greg.skitracker.features.settings

import android.Manifest
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BatteryStd
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.NotificationManagerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.safety.ReadinessCheck
import com.greg.skitracker.core.safety.ReadinessCheck.Level
import com.greg.skitracker.core.safety.ReadinessCheck.Topic
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.FoldCard
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import kotlin.math.roundToInt

private val Level.icon: ImageVector
    get() = when (this) {
        Level.GOOD -> Icons.Filled.CheckCircle
        Level.HINT -> Icons.Filled.Info
        Level.PROBLEM -> Icons.Filled.Warning
    }

private val Level.color: Color
    get() = when (this) {
        Level.GOOD -> AppColors.success
        Level.HINT -> AppColors.accent
        Level.PROBLEM -> AppColors.danger
    }

/** „Startklar?“ für den Abend davor: was für einen vollständigen Skitag noch fehlt, und der Weg dorthin (wie `ReadinessView.swift`). */
@Composable
fun ReadinessScreen() {
    val context = LocalContext.current
    val nav = navigator
    var input by remember { mutableStateOf(collect(context)) }
    // Auch nach dem Rückweg aus den Android-Einstellungen
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { input = collect(context) }
    val check = ReadinessCheck(input)
    val problems = check.items.count { it.level == Level.PROBLEM }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Startklar?", onBack = { nav.pop() })
        PageScroll(Spacing.m) {
            AppCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Icon(check.worst.icon, null, Modifier.size(36.dp), tint = check.worst.color)
                    Column(Modifier.weight(1f)) {
                        Text(if (check.worst == Level.PROBLEM) "Noch nicht startklar" else "Startklar!", style = AppText.title, color = AppColors.textPrimary)
                        Text(
                            when {
                                check.worst == Level.GOOD -> "Alles passt für den nächsten Skitag."
                                check.worst == Level.HINT -> "Aufzeichnen klappt, ein paar Dinge könnten besser sein."
                                problems == 1 -> "Ein Punkt verhindert einen vollständigen Skitag."
                                else -> "$problems Punkte verhindern einen vollständigen Skitag."
                            },
                            fontSize = 15.sp, color = AppColors.textSecondary,
                        )
                    }
                }
            }
            val open = check.items.filter { it.level != Level.GOOD }
            val good = check.items - open.toSet()
            val rows: @Composable (List<ReadinessCheck.Item>) -> Unit = { items ->
                items.forEachIndexed { i, item ->
                    Row(Modifier.fillMaxWidth().padding(vertical = Spacing.xs).semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        Icon(
                            item.level.icon, if (item.level == Level.GOOD) "In Ordnung" else if (item.level == Level.HINT) "Hinweis" else "Problem",
                            Modifier.size(24.dp), tint = item.level.color,
                        )
                        Column {
                            Text(title(item.topic), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                            Text(detail(item, input), fontSize = 13.sp, color = AppColors.textSecondary)
                        }
                    }
                    if (i < items.lastIndex) HorizontalDivider(color = AppColors.stroke)
                }
            }
            if (open.isNotEmpty()) AppCard(padding = Spacing.m) { rows(open) }
            if (good.isNotEmpty()) FoldCard("In Ordnung", "${good.size}", initiallyOpen = open.isEmpty()) { rows(good) }
            SecondaryButton("Android-Einstellungen für Skitracker", Modifier.fillMaxWidth(), Icons.Filled.Settings) {
                context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}")))
            }
            if (input.batteryOptimized) SecondaryButton("Akku-Optimierung öffnen", Modifier.fillMaxWidth(), Icons.Filled.BatteryStd) {
                runCatching { context.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }
            }
        }
    }
}

private fun granted(context: Context, permission: String) =
    androidx.core.content.ContextCompat.checkSelfPermission(context, permission) == android.content.pm.PackageManager.PERMISSION_GRANTED

private fun collect(context: Context): ReadinessCheck.Input {
    val c = context.container
    val fine = granted(context, Manifest.permission.ACCESS_FINE_LOCATION)
    val coarse = granted(context, Manifest.permission.ACCESS_COARSE_LOCATION)
    val (level, saving) = c.deviceState()
    val source = c.settings.source.value
    return ReadinessCheck.Input(
        location = when {
            !fine && !coarse -> ReadinessCheck.Location.DENIED
            granted(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) -> ReadinessCheck.Location.ALWAYS
            else -> ReadinessCheck.Location.WHEN_IN_USE
        },
        preciseLocation = fine,
        notifications = NotificationManagerCompat.from(context).areNotificationsEnabled(),
        freeSpace = c.freeStorage(),
        battery = level,
        isCharging = level == null,
        lowPowerMode = saving,
        batteryOptimized = !(context.getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(context.packageName),
        replayMode = source.replayFileName != null,
        walkingTest = source.walkingTest,
        hasMap = c.defaultResort != null,
        needsExport = c.autoBackup.needsExport(c.store.days.value.count { !it.isActive }),
    )
}

private fun title(topic: Topic): String = when (topic) {
    Topic.LOCATION -> "Standort"
    Topic.MODE -> "Echte Sensoren"
    Topic.STORAGE -> "Freier Speicher"
    Topic.MAP -> "Karte"
    Topic.BATTERY -> "Akku"
    Topic.OPTIMIZATION -> "Akku-Optimierung"
    Topic.NOTIFICATIONS -> "Mitteilungen"
    Topic.RESTART -> "Weiter nach einem Abbruch"
    Topic.BACKUP -> "Kopie deiner Skitage"
}

private fun detail(item: ReadinessCheck.Item, i: ReadinessCheck.Input): String {
    val good = item.level == Level.GOOD
    return when (item.topic) {
        Topic.LOCATION -> when {
            i.location == ReadinessCheck.Location.DENIED -> "Nicht erlaubt, es wird nichts aufgezeichnet. Berechtigungen → Standort → Bei Nutzung der App zulassen."
            good -> "Erlaubt und genau."
            else -> "„Genauer Standort“ ist aus, so werden keine Abfahrten erkannt. Berechtigungen → Standort."
        }
        Topic.MODE -> if (i.replayMode) "Testmodus: Es läuft ein Replay statt der Sensoren. Einstellungen → Entwickler → Testmodus → Datenquelle."
            else if (i.walkingTest) "„Test beim Gehen“ ist an, der Tag zählt dann nicht. Einstellungen → Entwickler → Testmodus." else "Kein Testmodus an."
        Topic.STORAGE -> i.freeSpace?.let { free -> if (good) "${Format.bytes(free)} frei." else "Nur ${Format.bytes(free)} frei. Schaff vor dem Skitag etwas Platz." } ?: "Unbekannt."
        Topic.MAP -> if (good) "An Bord, geht ohne Netz." else "Fehlt oder lässt sich nicht öffnen. Installiere die App neu, vorher ein Backup machen."
        Topic.BATTERY -> {
            val percent = i.battery?.let { "${(it * 100).roundToInt()} %" }
            when {
                i.isCharging -> "Lädt gerade."
                i.lowPowerMode -> "Der Energiesparmodus ist an, die App misst dann sparsamer."
                percent == null -> "Unbekannt."
                good -> percent
                else -> "$percent. Lade vor dem Skitag voll, Kälte kostet zusätzlich."
            }
        }
        Topic.OPTIMIZATION -> if (good) "Android lässt die App laufen."
            else "Android kann die App zum Stromsparen beenden. Stell Skitracker auf „Keine Beschränkungen“; auf Xiaomi zusätzlich „Autostart“ erlauben."
        Topic.NOTIFICATIONS -> if (good) "Erlaubt." else "Aus. Dann erfährst du nichts, wenn die Aufzeichnung abbricht oder der letzte Heimweg schließt."
        Topic.RESTART -> if (good) "Beendet Android die App, geht der Skitag von selbst weiter."
            else "Beendet Android die App, musst du sie selbst wieder öffnen. Einstellungen → Automatik & Sicherheit → „Nach Abbruch weiter aufzeichnen“."
        Topic.BACKUP -> if (good) "Aktuell genug." else "Schon lange keine Kopie außerhalb des Handys. Einstellungen → Skitage sichern."
    }
}
