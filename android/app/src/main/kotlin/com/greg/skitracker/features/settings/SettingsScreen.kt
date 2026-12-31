package com.greg.skitracker.features.settings

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.CompareArrows
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BatteryStd
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.GpsFixed
import androidx.compose.material.icons.filled.Checklist
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.filled.Watch
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Science
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.filled.Headphones
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.greg.skitracker.app.AppVersion
import com.greg.skitracker.app.MainActivity
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.backup.BackupFile
import com.greg.skitracker.core.power.AutomationSettings
import com.greg.skitracker.core.power.PowerProfile
import com.greg.skitracker.core.power.PowerSettings
import com.greg.skitracker.core.power.SensorPlan
import com.greg.skitracker.core.replay.RawDataStore
import com.greg.skitracker.core.settings.SettingsItem
import com.greg.skitracker.core.store.GpxImportService
import com.greg.skitracker.designsystem.summary
import com.greg.skitracker.core.sensors.LocationConfiguration
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.explanation
import com.greg.skitracker.designsystem.rememberPageScroll
import com.greg.skitracker.designsystem.title
import com.greg.skitracker.services.AutoStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.format.DateTimeFormatter

private enum class Page(val title: String) { MAIN("Einstellungen"), POWER("Akku & GPS"), AUTOMATION("Automatik & Sicherheit"), TEST("Testmodus"),
    BACKUP("Skitage sichern"), NEWS("Was ist neu"), SOURCES("Quellen und Lizenzen"), DEVELOPER("Entwickler");

    val parent: Page get() = if (this == TEST) DEVELOPER else MAIN
}

/** Einstellungen (wie `SettingsView.swift`), Unterseiten ohne eigene Navigation. */
@Composable
fun SettingsScreen(embedded: Boolean = false) {
    val nav = navigator
    var page by rememberSaveable { mutableStateOf(Page.MAIN) }
    var query by rememberSaveable { mutableStateOf("") }
    // Jede Unterseite hat ihre eigene Stelle; geschlossene beginnen beim nächsten Öffnen wieder oben.
    val pages = rememberSaveableStateHolder()
    LaunchedEffect(page) { Page.entries.filter { it != page && it != page.parent && it != Page.MAIN }.forEach { pages.removeState(it.name) } }
    BackHandler(page != Page.MAIN) { page = page.parent }
    BackHandler(page == Page.MAIN && query.isNotEmpty()) { query = "" }
    Column(Modifier.fillMaxSize()) {
        // Im Profil-Tab eingebettet: kein Kopf auf der Hauptseite, Unterseiten führen zurück zur Hauptseite.
        if (!embedded || page != Page.MAIN) {
            ScreenHeader(page.title, onBack = { if (page == Page.MAIN) nav.pop() else page = page.parent })
        }
        pages.SaveableStateProvider(page.name) { Column(
            Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(horizontal = Spacing.l, vertical = Spacing.s),
            verticalArrangement = Arrangement.spacedBy(Spacing.l),
        ) {
            if (page == Page.MAIN) SearchField(query) { query = it }
            when (page) {
                Page.MAIN -> if (query.isBlank()) MainPage { page = it } else SearchResults(query) { page = it }
                Page.POWER -> PowerPage()
                Page.AUTOMATION -> AutomationPage()
                Page.TEST -> TestModePage()
                Page.BACKUP -> BackupPage()
                Page.NEWS -> NewsPage()
                Page.SOURCES -> SourcesPage()
                Page.DEVELOPER -> DeveloperPage { page = it }
            }
            Spacer(Modifier.size(Spacing.xl))
        } }
    }
}

/** Fünf Gruppen nach Frage: Was misst sie? Was meldet sie? Wo ist Zuhause? Meine Daten. Die App selbst (iOS 4.83). */
@Composable
private fun MainPage(open: (Page) -> Unit) {
    val c = LocalContext.current.container
    val nav = navigator
    val power by c.settings.power.collectAsState()
    val automation by c.settings.automation.collectAsState()
    val source by c.settings.source.collectAsState()
    val update by c.updates.state.collectAsState()
    val recording by c.tracking.live.collectAsState()
    LaunchedEffect(Unit) { c.updates.check(recording = recording.isRecording, interval = com.greg.skitracker.infrastructure.UpdateService.SETTINGS_INTERVAL) }

    // Oben nur, wenn es wirklich etwas Neues gibt
    if (update.newer != null) Group("Neue Version", footer = "Das APK lädt der Browser; antippen installiert es.") { UpdateRows() }

    Group("Skitag") {
        NavRow("Startklar?", Icons.Filled.Checklist, AppColors.success) { nav.push(Screen.Readiness) }
        NavRow("Akku & GPS", Icons.Filled.BatteryStd, AppColors.success, c.recordingPower(power).activeProfile().title) { open(Page.POWER) }
        NavRow(Page.AUTOMATION.title, Icons.Filled.AutoAwesome, AppColors.accent, automationSummary(automation)) { open(Page.AUTOMATION) }
    }

    Group("Nach der Abfahrt") {
        RatingReminderRow()
        RunVoiceRow()
    }

    Group("Unterwegs", footer = "Die Erinnerung kommt eine halbe Stunde, bevor der letzte Weg nach Hause schließt.") {
        HomeBaseRow()
        HomeReminderRow()
        NavigationVoiceRow()
    }

    Group("Daten und Karte") {
        NavRow("Skitage sichern", Icons.Filled.Upload, AppColors.success) { open(Page.BACKUP) }
        SunWeatherRow()
        ToggleRow("Weltkarte online", source.mapOnlineDetail, icon = Icons.Filled.Public) { on -> c.settings.updateSource { it.copy(mapOnlineDetail = on) } }
    }

    Group("App") {
        if (update.newer == null) UpdateRows()
        NavRow("Was ist neu", Icons.Filled.AutoAwesome, AppColors.accent, AppVersion.display) { open(Page.NEWS) }
        NavRow("Quellen und Lizenzen", Icons.Filled.Public, AppColors.accent) { open(Page.SOURCES) }
        NavRow("Entwickler", Icons.Filled.Science, AppColors.warning, if (source.replayFileName != null || source.walkingTest) "Testmodus an" else null) { open(Page.DEVELOPER) }
    }
}

/** Neue Version laden oder danach suchen. */
@Composable
private fun UpdateRows() {
    val context = LocalContext.current
    val c = context.container
    val scope = rememberCoroutineScope()
    val update by c.updates.state.collectAsState()
    val u = update.newer
    if (u != null) {
        Text("Neu: ${u.number} (Build ${u.build}${if (u.patch > 0) ".${u.patch}" else ""})" + (u.size?.let { " · ${com.greg.skitracker.designsystem.Format.bytes(it)}" } ?: ""),
            style = MaterialTheme.typography.bodyMedium, color = AppColors.textPrimary)
        for (n in u.notes.take(6)) Text("• $n", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
        ActionRow("Neue Version laden", Icons.Filled.Download) {
            context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, Uri.parse(u.download)))
        }
    } else {
        ActionRow(if (update.checking) "Suche …" else "Nach Update suchen", Icons.Filled.Refresh) { scope.launch { c.updates.check(force = true) } }
        update.checked?.let {
            Text(
                if (update.failed) "Gerade nicht erreichbar." else "Aktuell (geprüft ${com.greg.skitracker.designsystem.Format.shortDay(it)}, ${com.greg.skitracker.designsystem.Format.time(it)}).",
                style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary,
            )
        }
    }
}

@Composable
private fun RatingReminderRow() {
    val c = LocalContext.current.container
    val on by c.ratingPrompt.reminds.collectAsState()
    ToggleRow(SettingsItem.RATING_REMINDER.title, on, icon = Icons.Filled.Star) { c.ratingPrompt.setReminds(it) }
}

@Composable
private fun SunWeatherRow() {
    val c = LocalContext.current.container
    val source by c.settings.source.collectAsState()
    ToggleRow(SettingsItem.SUN_WEATHER.title, source.sunWeather, icon = Icons.Filled.WbSunny) { on -> c.settings.updateSource { it.copy(sunWeather = on) } }
}

@Composable
private fun RunVoiceRow() {
    val c = LocalContext.current.container
    var on by remember { mutableStateOf(c.announcesRuns) }
    ToggleRow(SettingsItem.RUN_VOICE.title, on, icon = Icons.Filled.Headphones) { on = it; c.announcesRuns = it }
}

@Composable
private fun HomeBaseRow() {
    val c = LocalContext.current.container
    var base by remember { mutableStateOf(c.wayHome.base) }
    PickerRow(SettingsItem.HOME_BASE.title, com.greg.skitracker.core.routing.WayHome.Base.entries, base, { it.title }) { base = it; c.wayHome.base = it }
}

@Composable
private fun HomeReminderRow() {
    val c = LocalContext.current.container
    var on by remember { mutableStateOf(c.wayHome.remind) }
    ToggleRow(SettingsItem.HOME_REMINDER.title, on, icon = Icons.Filled.Notifications) { on = it; c.wayHome.remind = it }
}

@Composable
private fun NavigationVoiceRow() {
    val c = LocalContext.current.container
    val state by c.navigation.state.collectAsState()
    ToggleRow(SettingsItem.NAVIGATION_VOICE.title, state.speaks, icon = Icons.AutoMirrored.Filled.VolumeUp) { c.navigation.setSpeaks(it) }
}

@Composable
private fun BackupPage() {
    val context = LocalContext.current
    val c = context.container
    val scope = rememberCoroutineScope()
    val recording by c.tracking.live.collectAsState()
    var backupMessage by remember { mutableStateOf<String?>(null) }
    var importing by remember { mutableStateOf(false) }

    val exporter = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            backupMessage = withContext(Dispatchers.IO) {
                runCatching {
                    val text = c.store.exportBackup(AppVersion.display, System.currentTimeMillis() / 1000.0, c.ratings.book).encode()
                    context.contentResolver.openOutputStream(uri)!!.use { it.write(text.toByteArray()) }
                    c.autoBackup.noteExport()
                    "Backup gespeichert."
                }.getOrElse { "Export fehlgeschlagen: ${it.message}" }
            }
        }
    }
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri == null || importing) return@rememberLauncherForActivityResult
        importing = true
        backupMessage = "Backup wird eingespielt …"
        scope.launch {
            backupMessage = withContext(Dispatchers.IO) {
                runCatching {
                    val text = context.contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() }
                    val file = BackupFile.decode(text)
                    val count = c.store.importBackup(file)
                    val ratings = file.ratings?.let { c.ratings.merge(it) } ?: 0
                    val rated = when (ratings) { 0 -> ""; 1 -> " 1 Pisten-Bewertung übernommen."; else -> " $ratings Pisten-Bewertungen übernommen." }
                    val unreadable = c.store.unreadableDays
                    val done = if (count == 0 && unreadable.isEmpty()) "Alle Skitage aus dieser Datei sind schon da."
                        else if (count == 1) "1 Skitag eingespielt." else "$count Skitage eingespielt."
                    if (unreadable.isEmpty()) done + rated else done + rated + " Nicht lesbar: " + unreadable.joinToString(", ") {
                        java.time.Instant.ofEpochSecond(it.toLong()).atZone(java.time.ZoneId.systemDefault()).format(java.time.format.DateTimeFormatter.ofPattern("d.M.yyyy"))
                    } + ". Aktualisiere die App oder nimm ein älteres Backup."
                }.getOrElse { "Import fehlgeschlagen: ${it.message}" }
            }
            importing = false
        }
    }
    var gpxMessage by remember { mutableStateOf<String?>(null) }
    val gpxImporter = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris: List<Uri> ->
        if (uris.isEmpty() || importing) return@rememberLauncherForActivityResult
        importing = true
        gpxMessage = "Skitage werden übernommen …"
        scope.launch {
            gpxMessage = withContext(Dispatchers.Default) {
                GpxImportService(c.store).importFiles(uris.map { uri ->
                    val name = fileName(context, uri)
                    GpxImportService.Source(name) { context.contentResolver.openInputStream(uri)!!.use { it.readBytes() } }
                }).text
            }
            importing = false
        }
    }

    val auto by c.autoBackup.state.collectAsState()
    val days by c.store.days.collectAsState()
    Group(
        "Daten",
        footer = "Automatisch: nach jedem Skitag ein Backup in „Downloads/Skitracker“, die letzten drei bleiben (übersteht auch ein Löschen der App). " +
            "Gegen ein verlorenes Handy hilft nur eine Kopie woanders: ab und zu exportieren, z. B. in Google Drive. Das Format ist dasselbe wie auf dem iPhone.",
    ) {
        ToggleRow("Automatisches Backup", auto.enabled, icon = Icons.Filled.Upload) { on -> c.autoBackup.setEnabled(on) }
        auto.lastBackup?.let { ValueLine("Letztes automatisches", com.greg.skitracker.designsystem.Format.shortDay(it) + ", " + com.greg.skitracker.designsystem.Format.time(it)) }
        auto.error?.let { Text("Automatisches Backup fehlgeschlagen: $it", style = MaterialTheme.typography.bodySmall, color = AppColors.danger) }
        if (c.autoBackup.needsExport(days.count { !it.isActive })) {
            Text("Seit über 14 Tagen keine Kopie außerhalb des Handys. Exportiere ein Backup, z. B. in Google Drive.", style = MaterialTheme.typography.bodySmall, color = AppColors.warning)
        }
        ActionRow("Backup exportieren", Icons.Filled.Upload) {
            exporter.launch("Skitracker-Backup-${LocalDate.now().format(DateTimeFormatter.ISO_LOCAL_DATE)}.json")
        }
        ActionRow("Backup importieren", Icons.Filled.Download) { if (!importing) importer.launch(arrayOf("application/json", "application/octet-stream", "*/*")) }
        backupMessage?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary) }
        ActionRow("Skitage aus anderer App (GPX)", Icons.Filled.Route, if (recording.isRecording) AppColors.textTertiary else AppColors.accent) {
            if (recording.isRecording) gpxMessage = "Geht erst nach dem Skitag."
            else if (!importing) gpxImporter.launch(arrayOf("application/gpx+xml", "application/xml", "text/xml", "application/octet-stream", "*/*"))
        }
        gpxMessage?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary) }
    }
}

/** Alle Neuerungen, nach Version zusammengefasst. */
@Composable
private fun NewsPage() {
    for (release in AppVersion.releases) {
        Group(if (release.version == AppVersion.NUMBER) "${AppVersion.display}, ${AppVersion.DATE}" else release.version) {
            for (change in release.changes) Text(change, style = MaterialTheme.typography.bodyMedium, color = AppColors.textPrimary, modifier = Modifier.padding(vertical = 2.dp))
        }
    }
}

/** Woher Karte, Wetter, Lawinenstufe und Betriebsstatus kommen. */
@Composable
private fun SourcesPage() {
    val c = LocalContext.current.container
    Group("Karte") {
        for (line in listOfNotNull(
            "Kartendaten © OpenStreetMap-Mitwirkende, aufbereitet von OpenSkiMap (ODbL).", c.defaultResort?.manifest?.attribution,
            com.greg.skitracker.core.map.MapStyle.ONLINE_ATTRIBUTION, "Gelände © Mapterhorn, Grundkarte Protomaps.",
        ).distinct()) SourceLine(line)
    }
    Group("Aktuelles") {
        SourceLine(com.greg.skitracker.core.weather.OpenMeteo.ATTRIBUTION)
        SourceLine("Lawinenstufe: ${com.greg.skitracker.core.status.AvalancheBulletin.ATTRIBUTION}")
        SourceLine("Offene Lifte und Pisten: ischgl.com, ohne Gewähr")
    }
}

@Composable
private fun SourceLine(text: String) = Text(text, style = MaterialTheme.typography.bodyMedium, color = AppColors.textPrimary, modifier = Modifier.padding(vertical = 2.dp))

@Composable
private fun DeveloperPage(open: (Page) -> Unit) {
    val c = LocalContext.current.container
    val nav = navigator
    val source by c.settings.source.collectAsState()
    Group("Sensoren", footer = if (c.hasBarometer) "Barometer aus: Höhe nur aus dem GPS, wie auf einem Handy ohne Barometer. Gilt sofort." else null) {
        NavRow("Sensor-Labor", Icons.Filled.Science, AppColors.accent) { nav.push(Screen.SensorLab) }
        NavRow("Sensoren live", Icons.Filled.Sensors, AppColors.accent) { nav.push(Screen.SensorDebug) }
        if (c.hasBarometer) ToggleRow("Barometer benutzen", source.usesBarometer) { on ->
            c.settings.updateSource { it.copy(usesBarometer = on) }
            c.tracking.settingsChanged()
        }
    }
    Group("Erkennung") {
        NavRow("Auswertung prüfen", Icons.Filled.Science, AppColors.accent) { nav.push(Screen.ReplayCheck) }
        NavRow("Erkennung ausprobieren", Icons.Filled.Tune, AppColors.accent) { nav.push(Screen.DetectionLab) }
        NavRow("Replay-Diagnose", Icons.Filled.PlayArrow, AppColors.accent) { nav.push(Screen.ReplayDiagnostics) }
        NavRow("Fusion A/B", Icons.Filled.CompareArrows, AppColors.accent) { nav.push(Screen.FusionCompare) }
    }
    Group("Testen und Fehler suchen") {
        NavRow(
            "Testmodus", Icons.Filled.Science, AppColors.warning,
            when { source.replayFileName != null -> "Replay"; source.walkingTest -> "Gehen"; else -> "Aus" },
        ) { open(Page.TEST) }
        NavRow("Huawei Band", Icons.Filled.Watch, AppColors.warning, if (source.bandTest) "Sensor" else if (source.bandDisplay) "Anzeige" else "Aus") { nav.push(Screen.BandTest) }
        NavRow("KI-Technikanalyse", Icons.Filled.Videocam, AppColors.warning) { nav.push(Screen.Coach) }
        NavRow("Protokolle", Icons.Filled.Sensors, AppColors.accent) { nav.push(Screen.RecordingLogs) }
    }
}

private fun automationSummary(a: AutomationSettings): String {
    val on = listOfNotNull(if (a.autoStart) "Auto-Start" else null, if (a.autoStop) "Auto-Stopp" else null, if (a.fallHint) "Sturz-Hinweis" else null)
    return when (on.size) { 0 -> "Aus"; 1 -> on[0]; else -> "${on.size} an" }
}

@Composable
private fun PowerPage() {
    val c = LocalContext.current.container
    val scope = rememberCoroutineScope()
    val power by c.settings.power.collectAsState()
    val battery by c.settings.battery.collectAsState()
    var showsDetails by remember { mutableStateOf(false) }
    var usage by remember { mutableStateOf(RawDataStore.Usage()) }
    var confirmDelete by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { usage = withContext(Dispatchers.IO) { c.rawData.usage() } }
    fun update(f: (PowerSettings) -> PowerSettings) {
        c.settings.updatePower(f); c.tracking.settingsChanged()
    }
    val active = power.activeProfile()
    val plan = power.plan()

    Group("Genauigkeit & Akku", footer = active.explanation + rawHint(plan)) {
        for (profile in PowerProfile.templates + PowerProfile.CUSTOM) {
            ProfileRow(profile, power.profile == profile, battery.perHour(profile, power.plan(profile))) {
                update {
                    val base = if (profile == PowerProfile.CUSTOM && it.customPlan == null) it.copy(customPlan = it.plan(it.profile)) else it
                    base.copy(profile = profile)
                }
            }
        }
    }

    Group(footer = "Stellt nur für heute auf „Maximal“ und fällt nach dem Skitag auf „${power.profile.title}“ zurück.") {
        ToggleRow("Maximal für heute", power.isMaximumForToday(), icon = Icons.Filled.GpsFixed) { on ->
            update { it.copy(maximumForDay = if (on) PowerSettings.nowSeconds() else null) }
        }
    }

    Group(
        if (power.profile == PowerProfile.CUSTOM) "Eigener Plan" else "Plan „${power.profile.title}“",
        footer = "Auto-Pause: steht man länger als 2 Minuten (Hütte, Anstehen), misst GPS nur noch grob; Barometer und Bewegungssensor wecken es " +
            "sofort wieder. Fusion: GPS, Beschleunigung, Gyroskop und Barometer werden je Abfahrt zusammengerechnet und geglättet; die Bahn zeigt " +
            "dann die Schwungform.",
    ) {
        if (power.profile == PowerProfile.CUSTOM) {
            CustomPlanEditor(power.plan(PowerProfile.CUSTOM)) { p -> update { it.copy(customPlan = p) } }
        } else {
            ToggleRow("GPS im Lift drosseln", power.throttleInLift) { on -> update { it.copy(throttleInLift = on) } }
            ToggleRow("Auto-Pause", power.autoPause) { on -> update { it.copy(autoPause = on) } }
            Row(Modifier.fillMaxWidth().clickable { showsDetails = !showsDetails }.padding(vertical = Spacing.s)) {
                Text("Details", color = AppColors.textPrimary, modifier = Modifier.weight(1f))
                Text(if (showsDetails) "▲" else "▼", color = AppColors.textTertiary)
            }
            if (showsDetails) {
                PlanSummary(power.plan(power.profile))
                ActionRow("Anpassen …", Icons.Filled.Tune) {
                    update { it.copy(customPlan = it.plan(it.profile), profile = PowerProfile.CUSTOM) }
                }
            }
        }
    }

    Group(
        "Aufkantwinkel & Sprünge",
        footer = "Misst während der Abfahrten mit Gyroskop und Beschleunigungssensor Aufkantwinkel, Kurven, G-Kraft und Sprünge. " +
            "Im Lift und in Pausen aus. Kostet etwas Akku (geschätzt 1–3 % pro Skitag); ausschalten spart ihn. Gilt ab der nächsten Aufzeichnung." +
            when (power.profile) {
                PowerProfile.BATTERY_SAVER -> " Im Akku-Sparer immer aus."
                PowerProfile.TECHNIQUE, PowerProfile.PRECISE -> " In „Technik“ und „Maximal“ immer an."
                PowerProfile.CUSTOM -> " Bei „Benutzerdefiniert“ im eigenen Plan einstellbar."
                PowerProfile.BALANCED -> ""
            },
    ) {
        ToggleRow("Technik-Analyse", power.motionAnalysis, icon = Icons.Filled.DownhillSkiing, enabled = power.profile == PowerProfile.BALANCED) { on ->
            c.settings.updatePower { it.copy(motionAnalysis = on) }; c.tracking.settingsChanged()
        }
    }

    val auto = power.autoSave
    Group(
        "Automatisch sparen",
        footer = "Wechselt während der Aufnahme auf das gewählte Profil, wenn der Akku unter die Grenze fällt (bis zum Ende des Skitags) " +
            "oder solange der Energiesparmodus von Android an ist. Auf „Heute“ steht dann der Grund.",
    ) {
        ToggleRow("Bei wenig Akku", auto.belowBatteryPercent != null) { on ->
            update { it.copy(autoSave = it.autoSave.copy(belowBatteryPercent = if (on) 20 else null)) }
        }
        auto.belowBatteryPercent?.let { limit ->
            StepperRow(
                "Unter", "$limit %",
                onMinus = { update { it.copy(autoSave = it.autoSave.copy(belowBatteryPercent = (limit - 5).coerceAtLeast(10))) } },
                onPlus = { update { it.copy(autoSave = it.autoSave.copy(belowBatteryPercent = (limit + 5).coerceAtMost(50))) } },
            )
        }
        ToggleRow("Im Energiesparmodus", auto.inLowPowerMode) { on -> update { it.copy(autoSave = it.autoSave.copy(inLowPowerMode = on)) } }
        if (auto.isEnabled) {
            PickerRow("Dann", listOf(PowerProfile.BATTERY_SAVER, PowerProfile.BALANCED), auto.fallbackProfile, { it.title }) { p ->
                update { it.copy(autoSave = it.autoSave.copy(fallbackProfile = p)) }
            }
        }
    }

    Group("Speicher", footer = "Ohne Rohdaten lässt sich eine Abfahrt nicht neu berechnen; fertige Ergebnisse bleiben erhalten.") {
        ValueLine("Bewegungs-Rohdaten", Format.bytes(usage.imuBytes))
        ValueLine("Replays (GPS, Barometer)", Format.bytes(usage.replayBytes))
        battery.averageFusionSeconds?.let { ValueLine("Fusion je Abfahrt", "≈ ${Format.decimal(it, 1)} s Rechenzeit") }
        if (usage.imuFiles > 0) {
            if (confirmDelete) {
                Text("Alle Bewegungs-Rohdaten löschen?", color = AppColors.textPrimary)
                Row {
                    ActionRow("Löschen", Icons.Filled.Delete, tint = AppColors.danger) {
                        confirmDelete = false
                        scope.launch {
                            usage = withContext(Dispatchers.IO) {
                                c.rawData.removeAllImu(keeping = c.tracking.currentRawFiles); c.rawData.usage()
                            }
                        }
                    }
                    Spacer(Modifier.width(Spacing.l))
                    ActionRow("Abbrechen", Icons.Filled.Close) { confirmDelete = false }
                }
            } else {
                ActionRow("Bewegungs-Rohdaten löschen", Icons.Filled.Delete, tint = AppColors.danger) { confirmDelete = true }
            }
        }
    }
}

private fun rawHint(plan: SensorPlan): String =
    if (!plan.motion.storesRaw) "" else " Speichert etwa ${plan.rawMegabytesPerHour.toInt()} MB Rohdaten pro Stunde Fahrt (im Lift pausiert)."

private fun keepTitle(days: Int?) = days?.let { "$it Tage" } ?: "immer"

/** Eine Vorlage in der Liste: Name, ein Satz, gemessener Verbrauch, Häkchen. */
@Composable
private fun ProfileRow(profile: PowerProfile, selected: Boolean, perHour: Double?, onSelect: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onSelect).padding(vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(profile.title, color = AppColors.textPrimary)
            Text(profile.summary, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
            Text(
                perHour?.let { "≈ ${Format.decimal(it, 1)} % pro Stunde gemessen" } ?: "Verbrauch: noch keine Daten",
                style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary,
            )
        }
        if (selected) Icon(Icons.Filled.Check, null, tint = AppColors.accent)
    }
}

/** Der aufgelöste Plan einer Vorlage, schreibgeschützt. */
@Composable
private fun PlanSummary(plan: SensorPlan) {
    ValueLine("GPS Fahrt", plan.runGPS.title)
    ValueLine("GPS Lift", if (plan.throttleInLift) plan.liftGPS.title else "wie Fahrt")
    ValueLine("GPS Pause", if (plan.autoPause) plan.pauseGPS.title else "aus (keine Auto-Pause)")
    ValueLine("Bewegungssensoren", plan.motion.title)
    ValueLine("Sensoren im Lift", if (plan.motion == SensorPlan.MotionLevel.OFF) "–" else if (plan.motionInLift) "an" else "pausiert")
    ValueLine("Fusion", if (plan.fusionEnabled) plan.fusion.title else "aus")
    ValueLine("Rohdaten behalten", if (plan.motion.storesRaw) keepTitle(plan.keepRawDays) else "–")
}

/** Alle Felder des eigenen Plans. */
@Composable
private fun CustomPlanEditor(plan: SensorPlan, onChange: (SensorPlan) -> Unit) {
    PickerRow("GPS Fahrt", LocationConfiguration.Accuracy.entries, plan.runGPS.accuracy, { it.title }) { a ->
        onChange(plan.copy(runGPS = plan.runGPS.copy(accuracy = a)))
    }
    StepperRow(
        "Punkt alle",
        if (plan.runGPS.distanceFilter == 0.0) "jede Messung" else "${plan.runGPS.distanceFilter.toInt()} m",
        onMinus = { onChange(plan.copy(runGPS = plan.runGPS.copy(distanceFilter = (plan.runGPS.distanceFilter - 1).coerceAtLeast(0.0)))) },
        onPlus = { onChange(plan.copy(runGPS = plan.runGPS.copy(distanceFilter = (plan.runGPS.distanceFilter + 1).coerceAtMost(50.0)))) },
    )
    if (plan.runGPS.distanceFilter > 0) {
        Text("Wer stillsteht, liefert so keine Punkte. Der Sturz-Hinweis braucht „jede Messung“.", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
    }
    ToggleRow("GPS im Lift drosseln", plan.throttleInLift) { onChange(plan.copy(throttleInLift = it)) }
    if (plan.throttleInLift) {
        PickerRow("GPS im Lift", LocationConfiguration.Accuracy.entries, plan.liftGPS.accuracy, { it.title }) { a ->
            onChange(plan.copy(liftGPS = plan.liftGPS.copy(accuracy = a)))
        }
    }
    ToggleRow("Auto-Pause", plan.autoPause) { onChange(plan.copy(autoPause = it)) }
    PickerRow("Bewegungssensoren", SensorPlan.MotionLevel.entries, plan.motion, { it.title }) { onChange(plan.copy(motion = it)) }
    ToggleRow("Sensoren auch im Lift", plan.motionInLift, enabled = plan.motion != SensorPlan.MotionLevel.OFF) { onChange(plan.copy(motionInLift = it)) }
    PickerRow("Fusion", SensorPlan.FusionTiming.entries, plan.fusion, { it.title }, enabled = plan.motion.storesRaw) { onChange(plan.copy(fusion = it)) }
    PickerRow("Rohdaten behalten", listOf<Int?>(3, 7, 14, 30, null), plan.keepRawDays, ::keepTitle, enabled = plan.motion.storesRaw) {
        onChange(plan.copy(keepRawDays = it))
    }
}

@Composable
private fun AutomationPage() {
    val context = LocalContext.current
    val c = context.container
    val automation by c.settings.automation.collectAsState()
    var resumed by remember { mutableIntStateOf(0) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { resumed++ }
    val background = remember(resumed, automation) { granted(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) }
    val monitoring = remember(resumed, automation) { AutoStart.refresh(context) }

    Group(
        "Automatik",
        footer = "Standard ist der Start von Hand. Auto-Start fragt einmal am Tag zwischen 7 und 15 Uhr per Mitteilung, ob der Tag starten soll: " +
            "an den Talstationen in Ischgl und Samnaun oder spätestens auf Idalp und Alp Trida (direkt starten erlaubt Android aus dem Hintergrund nicht). Auto-Stopp beendet den Tag, wenn du das Skigebiet 20 Minuten verlassen hast " +
            "oder ab 15 Uhr im Tal 45 Minuten keine Bewegung war (am Berg erst ab 19 Uhr). Der Sturz-Hinweis fragt nach einem abrupten Halt aus schneller Fahrt, ob alles in Ordnung ist; " +
            "er ruft nie selbst Hilfe. Beendet Android die App während des Skitags, kann sie nur mit dem Standort „Immer zulassen“ von selbst weitermachen. " +
            "Sonst kommt nach 20 Minuten eine Mitteilung.",
    ) {
        ToggleRow("Auto-Start im Skigebiet", automation.autoStart) { on ->
            c.settings.updateAutomation { it.copy(autoStart = on) }
            if (on) (context as? MainActivity)?.requestBackgroundLocation()
            resumed++
        }
        if (automation.autoStart) {
            ValueLine("Standort", if (background) "Immer erlaubt" else "Nur bei Nutzung")
            if (!background) {
                Text(
                    "Für den Auto-Start braucht Skitracker den Standort „Immer zulassen“. Falls die Abfrage nicht erscheint: " +
                        "Einstellungen → Apps → Skitracker → Berechtigungen → Standort → Immer zulassen.",
                    style = MaterialTheme.typography.bodySmall, color = AppColors.warning,
                    modifier = Modifier.clickable { (context as? MainActivity)?.requestBackgroundLocation() },
                )
            }
            ValueLine("Überwachung", if (monitoring) "aktiv" else "aus")
        }
        ToggleRow("Auto-Stopp", automation.autoStop) { on -> c.settings.updateAutomation { it.copy(autoStop = on) } }
        ToggleRow("Sturz-Hinweis", automation.fallHint) { on -> c.settings.updateAutomation { it.copy(fallHint = on) } }
        // Beendet Android die App, startet der Dienst von selbst neu, bekommt im Hintergrund aber nur mit „Immer zulassen“ GPS (iOS 4.43)
        Box(Modifier.fillMaxWidth().clickable(enabled = !background) { (context as? MainActivity)?.requestBackgroundLocation() }) {
            ValueLine("Nach Abbruch weiter aufzeichnen", if (background) "an" else "Einschalten")
        }
    }
}

private val speeds = listOf("1×" to 1.0, "60×" to 60.0, "300×" to 300.0, "Sofort" to 0.0)

@Composable
private fun TestModePage() {
    val c = LocalContext.current.container
    val source by c.settings.source.collectAsState()
    val live by c.tracking.live.collectAsState()
    val idle = live.state == com.greg.skitracker.core.session.TrackingSession.State.IDLE
    var replays by remember { mutableStateOf(emptyList<com.greg.skitracker.infrastructure.AppAssets.ReplayItem>()) }
    LaunchedEffect(Unit) { replays = withContext(Dispatchers.IO) { c.assets.replays() } }

    Group(
        footer = "Zum Ausprobieren ohne Piste: Die Aufzeichnung nutzt Schwellwerte für Gehtempo. Gehen in der Ebene oder bergab zählt als „Abfahrt“, " +
            "bergauf (ab etwa 5 % Steigung) als „Liftfahrt“, Stehen als Pause. Sturz-Hinweis und „Skigebiet verlassen“ sind aus. " +
            "Solche Tage sind im Verlauf markiert und zählen nicht in Statistik und Rekorden.",
    ) {
        ToggleRow("Test beim Gehen", source.walkingTest, enabled = idle) { on -> c.settings.updateSource { it.copy(walkingTest = on) } }
    }
    Group(footer = "Mit einem Replay zeichnet „Heute“ einen gespeicherten Skitag auf statt der echten Sensoren. Praktisch zum Ausprobieren ohne Piste.") {
        val options = listOf<String?>(null) + replays.map { it.name }
        PickerRow("Datenquelle", options, source.replayFileName, { name ->
            if (name == null) "Echte Sensoren" else "Replay: " + (replays.firstOrNull { it.name == name }?.displayName ?: name)
        }, enabled = idle) { name -> c.settings.updateSource { it.copy(replayFileName = name) } }
        if (source.replayFileName != null) {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                speeds.forEachIndexed { i, (label, value) ->
                    SegmentedButton(
                        selected = source.replaySpeed == value, onClick = { c.settings.updateSource { it.copy(replaySpeed = value) } },
                        shape = SegmentedButtonDefaults.itemShape(i, speeds.size),
                    ) { Text(label, style = MaterialTheme.typography.labelMedium) }
                }
            }
        }
    }
    Group(
        footer = "Speichert bei echten Aufzeichnungen alle Sensorwerte als Replay (etwa 10 MB pro Skitag) im App-Speicher unter „Replays“. " +
            "Damit lässt sich ein echter Tag später nachspielen und die Erkennung verbessern. Die Dateien erscheinen auch hier als Datenquelle.",
    ) {
        ToggleRow("Rohdaten mitschreiben", source.recordRawData) { on -> c.settings.updateSource { it.copy(recordRawData = on) } }
    }
}

private fun fileName(context: Context, uri: Uri): String = runCatching {
    context.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
}.getOrNull() ?: "Datei"

private fun granted(context: Context, permission: String) =
    ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

// MARK: Suche (wie `SettingsSearch.swift`)

@Composable
private fun SearchField(query: String, onChange: (String) -> Unit) {
    OutlinedTextField(
        value = query, onValueChange = onChange, modifier = Modifier.fillMaxWidth(), singleLine = true,
        placeholder = { Text("Einstellungen durchsuchen") },
        leadingIcon = { Icon(Icons.Filled.Search, null, tint = AppColors.textSecondary) },
        trailingIcon = { if (query.isNotEmpty()) IconButton(onClick = { onChange("") }) { Icon(Icons.Filled.Close, "Leeren") } },
        shape = RoundedCornerShape(Radius.m),
    )
}

/** Treffer: Schalter der Hauptseite direkt bedienbar, alles andere als Link an seinen Ort. */
@Composable
private fun SearchResults(query: String, open: (Page) -> Unit) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val power by c.settings.power.collectAsState()
    val source by c.settings.source.collectAsState()
    val auto by c.autoBackup.state.collectAsState()
    val hits = remember(query) { SettingsItem.matching(query).filter { it != SettingsItem.BAROMETER || c.hasBarometer } }
    if (hits.isEmpty()) {
        Text("Keine Einstellung zu „${query.trim()}“.", style = MaterialTheme.typography.bodyMedium, color = AppColors.textSecondary,
            modifier = Modifier.padding(Spacing.s))
        return
    }
    Group {
        for (item in hits) when (item) {
            SettingsItem.BAROMETER -> ToggleRow(item.title, source.usesBarometer) { on ->
                c.settings.updateSource { it.copy(usesBarometer = on) }; c.tracking.settingsChanged()
            }
            SettingsItem.SUN_WEATHER -> SunWeatherRow()
            SettingsItem.MAP_ONLINE -> ToggleRow(item.title, source.mapOnlineDetail, icon = Icons.Filled.Public) { on -> c.settings.updateSource { it.copy(mapOnlineDetail = on) } }
            SettingsItem.AUTO_BACKUP -> ToggleRow(item.title, auto.enabled, icon = Icons.Filled.Upload) { on -> c.autoBackup.setEnabled(on) }
            SettingsItem.RATING_REMINDER -> RatingReminderRow()
            SettingsItem.RUN_VOICE -> RunVoiceRow()
            SettingsItem.HOME_BASE -> HomeBaseRow()
            SettingsItem.HOME_REMINDER -> HomeReminderRow()
            SettingsItem.NAVIGATION_VOICE -> NavigationVoiceRow()
            SettingsItem.UPDATE -> UpdateRows()
            SettingsItem.BACKUP -> NavRow(item.title, Icons.Filled.Upload, AppColors.success) { open(Page.BACKUP) }
            SettingsItem.WHATS_NEW -> NavRow(item.title, Icons.Filled.AutoAwesome, AppColors.accent, AppVersion.display) { open(Page.NEWS) }
            SettingsItem.SOURCES -> NavRow(item.title, Icons.Filled.Public, AppColors.accent) { open(Page.SOURCES) }
            SettingsItem.POWER -> NavRow(item.title, Icons.Filled.BatteryStd, AppColors.success, power.profile.title) { open(Page.POWER) }
            SettingsItem.READINESS -> NavRow(item.title, Icons.Filled.Checklist, AppColors.success) { nav.push(Screen.Readiness) }
            SettingsItem.AUTOMATION -> NavRow(item.title, Icons.Filled.AutoAwesome, AppColors.accent) { open(Page.AUTOMATION) }
            SettingsItem.SENSOR_LAB -> NavRow(item.title, Icons.Filled.Science, AppColors.accent) { nav.push(Screen.SensorLab) }
            SettingsItem.REPLAY_DIAGNOSTICS -> NavRow(item.title, Icons.Filled.PlayArrow, AppColors.accent) { nav.push(Screen.ReplayDiagnostics) }
            SettingsItem.BAND_TEST -> NavRow(item.title, Icons.Filled.Watch, AppColors.warning) { nav.push(Screen.BandTest) }
            SettingsItem.COACH -> NavRow(item.title, Icons.Filled.Videocam, AppColors.warning) { nav.push(Screen.Coach) }
            SettingsItem.SENSORS_LIVE -> NavRow(item.title, Icons.Filled.Sensors, AppColors.accent) { nav.push(Screen.SensorDebug) }
            SettingsItem.FUSION_COMPARE -> NavRow(item.title, Icons.Filled.CompareArrows, AppColors.accent) { nav.push(Screen.FusionCompare) }
            SettingsItem.TEST_MODE -> NavRow(item.title, Icons.Filled.Science, AppColors.warning) { open(Page.TEST) }
            SettingsItem.REPLAY_CHECK -> NavRow(item.title, Icons.Filled.Science, AppColors.accent) { nav.push(Screen.ReplayCheck) }
            SettingsItem.DETECTION_LAB -> NavRow(item.title, Icons.Filled.Tune, AppColors.accent) { nav.push(Screen.DetectionLab) }
            SettingsItem.LOGS -> NavRow(item.title, Icons.Filled.Sensors, AppColors.accent) { nav.push(Screen.RecordingLogs) }
            else -> item.page?.let { where -> NavRow(item.title, Icons.Filled.Search, AppColors.accent, where.title) { open(Page.valueOf(where.name)) } }
        }
    }
}

// MARK: Bausteine

@Composable
private fun Group(title: String? = null, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        title?.let { Text(it.uppercase(), style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary, modifier = Modifier.padding(start = Spacing.s)) }
        AppCard(content = content)
        footer?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = AppColors.textTertiary, modifier = Modifier.padding(horizontal = Spacing.s)) }
    }
}

@Composable
private fun IconBadge(icon: ImageVector, tint: Color) {
    Box(Modifier.size(28.dp).background(AppColors.gradient(tint), RoundedCornerShape(Radius.s - 2.dp)), contentAlignment = Alignment.Center) {
        Icon(icon, null, tint = Color.White, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun NavRow(title: String, icon: ImageVector, tint: Color, value: String? = null, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
        IconBadge(icon, tint)
        Spacer(Modifier.width(Spacing.m))
        Text(title, color = AppColors.textPrimary, modifier = Modifier.weight(1f))
        value?.let { Text(it, Modifier.padding(start = Spacing.m), color = AppColors.textSecondary, style = MaterialTheme.typography.bodyMedium) }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = AppColors.textTertiary)
    }
}

@Composable
private fun ActionRow(title: String, icon: ImageVector, tint: Color = AppColors.accent, onClick: () -> Unit) {
    Row(Modifier.clickable(onClick = onClick).padding(vertical = Spacing.s), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = tint)
        Spacer(Modifier.width(Spacing.m))
        Text(title, color = tint)
    }
}

@Composable
private fun ToggleRow(title: String, checked: Boolean, icon: ImageVector? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) { IconBadge(icon, AppColors.accent); Spacer(Modifier.width(Spacing.m)) }
        Text(title, color = if (enabled) AppColors.textPrimary else AppColors.textTertiary, modifier = Modifier.weight(1f))
        Switch(checked, onChange, enabled = enabled, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.accent))
    }
}

@Composable
private fun ValueLine(title: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = Spacing.xs)) {
        Text(title, color = AppColors.textPrimary, modifier = Modifier.weight(1f))
        Text(value, color = AppColors.textSecondary)
    }
}

@Composable
private fun <T> PickerRow(title: String, options: List<T>, selected: T, label: (T) -> String, enabled: Boolean = true, onSelect: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.fillMaxWidth().clickable(enabled = enabled) { open = true }.padding(vertical = Spacing.s),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, color = if (enabled) AppColors.textPrimary else AppColors.textTertiary, modifier = Modifier.weight(1f))
            Text(label(selected), color = AppColors.accent, maxLines = 1, modifier = Modifier.weight(1f, fill = false))
        }
        DropdownMenu(open, { open = false }) {
            for (o in options) {
                DropdownMenuItem(
                    text = { Text(label(o)) }, onClick = { open = false; onSelect(o) },
                    trailingIcon = { if (o == selected) Icon(Icons.Filled.Check, null, tint = AppColors.accent) },
                )
            }
        }
    }
}

@Composable
private fun StepperRow(title: String, value: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = AppColors.textPrimary)
        Spacer(Modifier.width(Spacing.s))
        Text(value, color = AppColors.textSecondary, modifier = Modifier.weight(1f))
        IconButton(onClick = onMinus) { Text("−", style = MaterialTheme.typography.titleLarge, color = AppColors.accent) }
        IconButton(onClick = onPlus) { Text("+", style = MaterialTheme.typography.titleLarge, color = AppColors.accent) }
    }
}
