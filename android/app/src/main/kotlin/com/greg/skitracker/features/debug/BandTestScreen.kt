package com.greg.skitracker.features.debug

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.band.BandAnalyzer
import com.greg.skitracker.core.band.BandFile
import com.greg.skitracker.core.band.BandLink
import com.greg.skitracker.core.band.BandReport
import com.greg.skitracker.core.band.BandResult
import com.greg.skitracker.core.band.BandSection
import com.greg.skitracker.core.band.BandTuning
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.replay.RawSensorRecorder
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Dot
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.designsystem.pressable
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow

private val chestColor = Color(0xFF2A6FDB)
private val legColor = Color(0xFFE35D00)

/**
 * Entwickler → Huawei Band, mit zwei Modi. Anzeige: Das Band am Handgelenk zeigt die Live-Werte. Sensor (Band-Test): Handy (Brust)
 * und Band (Bein) gleichzeitig aufzeichnen und prüfen, was die Daten taugen. Nur zum Ausprobieren, die normale Auswertung der Skitage nutzt nichts davon.
 */
@Composable
fun BandTestScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val source by c.settings.source.collectAsState()
    val status by c.band.status.collectAsState()
    val live by c.tracking.live.collectAsState()
    val finishing by c.isFinishing.collectAsState()
    val owner = LocalLifecycleOwner.current
    DisposableEffect(source.bandTest, owner) {
        fun watch(on: Boolean) = c.band.setWatching(on && source.bandTest)
        val observer = LifecycleEventObserver { _, e ->
            if (e == Lifecycle.Event.ON_START) watch(true)
            if (e == Lifecycle.Event.ON_STOP) watch(false)
        }
        owner.lifecycle.addObserver(observer)   // meldet ON_START gleich nach, wenn die Ansicht schon sichtbar ist
        onDispose { owner.lifecycle.removeObserver(observer); c.band.setWatching(false) }
    }
    val files by produceState(emptyList<File>(), status.recording) {
        value = withContext(Dispatchers.IO) {
            c.assets.replayDirectory.listFiles().orEmpty().filter { it.extension == BandFile.FILE_EXTENSION && it.name != status.recording }.sortedByDescending { it.name }
        }
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Huawei Band", onBack = { nav.pop() })
        PageScroll(spacing = Spacing.m) {
            val mode = if (source.bandTest) BandMode.SENSOR else if (source.bandDisplay) BandMode.DISPLAY else BandMode.OFF
            // Der Sensor-Modus lässt sich nicht mitten in einer Aufnahme an- oder ausschalten, die Anzeige schon
            val locked = live.isRecording && source.bandTest
            GroupPicker(mode, BandMode.entries.map { it to it.title }, { new ->
                if (new != mode && !locked && !(live.isRecording && new == BandMode.SENSOR))
                    c.settings.updateSource { it.copy(bandTest = new == BandMode.SENSOR, bandDisplay = new == BandMode.DISPLAY) }
            })
            Note(when (mode) {
                BandMode.OFF -> "Sensor: Band am Schienbein, seine Bewegungsdaten werden mit aufgezeichnet. Anzeige: Band am Handgelenk, es zeigt die Werte vom Handy."
                BandMode.SENSOR -> "Solange das an ist, speichert jeder Skitag auch das Band. Dabei gilt immer das Profil „Maximal“, der Akku von Handy und Band hält also kürzer."
                BandMode.DISPLAY -> "Das Band zeigt während des Skitags Tempo, Höchsttempo, Temperatur und Status. Es misst nichts, dein Akku-Profil bleibt, wie es ist."
            })
            if (live.isRecording && mode != BandMode.DISPLAY) Note("Der Sensor-Modus lässt sich erst nach dem Skitag umschalten.")
            if (mode == BandMode.DISPLAY) DisplayMode(live.isRecording)
            if (source.bandTest) {
                if (source.replayFileName != null) Banner("Im Testmodus ist ein Replay als Datenquelle gewählt. Dann wird kein Band aufgezeichnet.")
                StatusCard(status, live.isRecording)
                if (live.isRecording) SecondaryButton(if (finishing) "Wird beendet …" else "Aufnahme beenden", Modifier.fillMaxWidth(), Icons.Filled.Stop, AppColors.danger) { if (!finishing) c.finishDay() }
                else PrimaryButton("Aufnahme starten", Modifier.fillMaxWidth(), Icons.Filled.PlayArrow) { c.startDay() }
                Note("Das ist ein normaler Skitag, du kannst ihn genauso auf „Heute“ starten. Ein Test zu Hause erscheint danach im Verlauf und lässt sich dort löschen.")
                AppCard {
                    SectionTitle("So testest du")
                    Step(1, "In „Gadgetbridge IMU“ das Band verbinden und „Live-Bewegungsdaten (IMU)“ einschalten. Beide Apps in den Android-Einstellungen vom Akkusparen ausnehmen.")
                    Step(2, "Band vorne ans vordere Schienbein, Display nach vorne, fest. Handy fest an die Brust.")
                    Step(3, "Aufnahme starten und 15 Sekunden ganz ruhig gerade stehen.")
                    Step(4, "Mindestens dreimal kräftig hüpfen, mit ungleichen Pausen. Daran gleicht die App die Uhren ab.")
                    Step(5, "Auf die Zehen kippen, auf die Fersen kippen, den Oberkörper drehen. Danach fahren oder ein paar Minuten gehen.")
                    Step(6, "Zum Schluss noch einmal hüpfen und beenden.")
                }
            }
            if (source.bandTest || files.isNotEmpty()) SectionTitle("Aufnahmen")
            if (files.isEmpty()) { if (source.bandTest) Note("Noch keine Aufnahme mit Band.") }
            else AppCard(padding = Spacing.m) {
                for (f in files) Row(
                    Modifier.fillMaxWidth().pressable { nav.push(Screen.BandRecording(f.nameWithoutExtension)) }.padding(vertical = Spacing.s),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(displayName(f.nameWithoutExtension), Modifier.weight(1f), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                    Text(Format.bytes(f.length()), color = AppColors.textSecondary)
                    Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
                }
            }
        }
    }
}

private enum class BandMode(val title: String) { OFF("Aus"), SENSOR("Sensor"), DISPLAY("Anzeige") }

/** Band am Handgelenk: Stand, Testwerte für zu Hause, Belegung von Zifferblatt und Tasten. */
@Composable
private fun DisplayMode(recording: Boolean) {
    val c = LocalContext.current.container
    val status by c.bandDisplay.status.collectAsState()
    val scope = rememberCoroutineScope()
    var test by remember { mutableStateOf<Job?>(null) }
    val installed = remember { c.bandDisplay.isInstalled }
    if (!installed) Banner("„Gadgetbridge IMU“ ist auf diesem Handy nicht installiert. Ohne sie kommt am Band nichts an.")
    AppCard {
        Text(
            when { status.testing -> "Schickt Testwerte …"; status.sending -> "Schickt Live-Werte"; else -> "Startet mit dem Skitag" },
            fontWeight = FontWeight.Bold, color = AppColors.textPrimary,
        )
        ValueRow("Letzte Taste vom Band", status.lastInput ?: "–")
        Note("Ob die Werte ankommen, siehst du nur am Band selbst.")
    }
    if (!recording) SecondaryButton(
        if (status.testing) "Test beenden" else "Eine Minute Testwerte schicken", Modifier.fillMaxWidth(),
        if (status.testing) Icons.Filled.Stop else Icons.Filled.PlayArrow,
    ) {
        if (status.testing) test?.cancel() else test = scope.launch(Dispatchers.Default) { c.bandDisplay.test() }
    }
    LaunchedEffect(recording) { if (recording) test?.cancel() }
    AppCard {
        SectionTitle("Das zeigt das Band")
        ValueRow("Zahl und Zahlenrad", "Tempo")
        ValueRow("Maximum", "Höchsttempo")
        ValueRow("Temperatur", "Auf deiner Höhe")
        ValueRow("Status", "Abfahrt, Lift, Pause, Bereit")
        ValueRow("Balken (Musik)", "Tempo, im Lift der Weg")
        Note("Seiten in der Musik-Ansicht: Piste, Lift oder Ort mit der Strecke von heute, Handy-Akku und Höhe, letzte Abfahrt, Tag. Mit laufender Navi kommt der nächste Schritt dazu.")
    }
    AppCard {
        SectionTitle("Tasten in der Musik-Ansicht")
        ValueRow("Vor / Zurück", "Seite wechseln")
        ValueRow("Play/Pause", "Erste Seite")
        ValueRow("Lauter / Leiser", "Im Snowboard-Kurs die Übung")
        Note("Solange Skitracker dort Text zeigt, steuern die Tasten nicht deine Musik.")
    }
    AppCard {
        SectionTitle("Snowboard-Übungen")
        Note("Unter Berg → „Snowboard lernen“ kannst du einschalten, dass das Band die Animation der gewählten Übung zeigt.")
    }
    AppCard {
        SectionTitle("So richtest du es ein")
        Step(1, "In „Gadgetbridge IMU“ das Band verbinden. Huawei Health darf nicht verbunden sein.")
        Step(2, "Am Band das Zifferblatt „ski-kombi“ wählen.")
        Step(3, "Beide Apps in den Android-Einstellungen vom Akkusparen ausnehmen.")
        Note("Das Zahlenrad bewegt sich erst ab 50 Schritten am Tag, die Zahl sofort. Die Temperatur kommt aus der gespeicherten Vorhersage.")
    }
}

@Composable
private fun StatusCard(s: BandLink.Status, recording: Boolean) {
    AppCard {
        val (title, color, icon) = when (s.phase) {
            BandLink.Phase.STREAMING -> Triple("Band sendet", AppColors.success, Icons.Filled.Check)
            BandLink.Phase.WAITING -> Triple("Verbunden, aber noch keine Daten", AppColors.warning, Icons.Filled.Remove)
            BandLink.Phase.NO_SERVER -> Triple("Gadgetbridge IMU antwortet nicht", AppColors.warning, Icons.Filled.Close)
            BandLink.Phase.CONNECTING, BandLink.Phase.OFF -> Triple("Verbindet …", AppColors.textSecondary, Icons.Filled.Remove)
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Icon(icon, null, tint = color)
            Text(title, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
        }
        when (s.phase) {
            BandLink.Phase.NO_SERVER -> Note("Öffne „Gadgetbridge IMU“ auf diesem Handy, verbinde das Band und schalte dort „Live-Bewegungsdaten (IMU)“ ein. Skitracker versucht es alle 2 Sekunden neu.")
            BandLink.Phase.WAITING -> Note("Ist das Band in Reichweite und in „Gadgetbridge IMU“ verbunden? Huawei Health darf nicht mit dem Band verbunden sein.")
            else -> {}
        }
        if (s.phase == BandLink.Phase.STREAMING) {
            ValueRow("Beschleunigung", rate(s.accelerationRate))
            ValueRow("Gyroskop", rate(s.gyroscopeRate))
        }
        if (s.unreadable > 0) Note("${s.unreadable} Pakete in unbekanntem Format.")
        if (s.recording != null) {
            ValueRow("Aufgezeichnet", "${s.recordedPackets} Pakete")
            ValueRow("Abbrüche", "${s.drops}")
        } else if (recording) Banner("Diese Aufnahme läuft ohne Band. Beende sie und starte neu.")
    }
}

/** Eine Aufnahme: Datenqualität, was sich damit messen lässt, und beide Geräte übereinander. */
@Composable
fun BandRecordingScreen(name: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val scope = rememberCoroutineScope()
    val source by c.settings.source.collectAsState()
    val days by c.store.days.collectAsState()
    val files = remember(name) {
        listOf(BandFile.FILE_EXTENSION, ImuFileCodec.FILE_EXTENSION, RawSensorRecorder.FILE_EXTENSION).map { File(c.assets.replayDirectory, "$name.$it") }
    }
    val outcome by produceState<Pair<Boolean, BandResult?>>(false to null, name) {
        value = true to withContext(Dispatchers.Default) {
            try { BandAnalyzer().analyze(files[0], files[1]) } catch (_: Exception) { null } catch (_: OutOfMemoryError) { null }
        }
    }
    val runs by produceState(emptyList<Pair<Double, Double>>(), name, days.size) {
        value = withContext(Dispatchers.IO) {
            days.firstOrNull { it.rawReplayName == files[2].name }?.let { d -> c.store.segments(d).filter { it.kind == SegmentKind.RUN }.map { it.start to it.end } }.orEmpty()
        }
    }
    var sharing by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    val result = outcome.second
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(displayName(name), onBack = { nav.pop() })
        PageScroll(spacing = Spacing.m) {
            when {
                !outcome.first -> Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Vergleicht Handy und Band …", Modifier.weight(1f), color = AppColors.textPrimary)
                    CircularProgressIndicator(Modifier.size(22.dp), color = AppColors.cobalt, strokeWidth = 2.dp)
                }
                result == null -> Banner("Zu wenige Banddaten für eine Auswertung, oder die Aufnahme ist zu lang. Du kannst die Dateien trotzdem teilen.")
                else -> {
                    QualityCard(result.report)
                    UseCard(result.report)
                    Comparison(result, runs, source.bandFlipped) { on -> c.settings.updateSource { it.copy(bandFlipped = on) } }
                }
            }
            if (outcome.first) {
                PrimaryButton(if (sharing) "Wird gepackt …" else "Alles teilen (ZIP)", Modifier.fillMaxWidth(), Icons.Filled.Share) {
                    if (!sharing) {
                        sharing = true
                        scope.launch { try { share(context, name, files, result?.report) } finally { sharing = false } }
                    }
                }
                SecondaryButton("Banddaten löschen", Modifier.fillMaxWidth(), Icons.Filled.Delete, AppColors.danger) { deleting = true }
            }
        }
    }
    if (deleting) AlertDialog(
        onDismissRequest = { deleting = false },
        title = { Text("Banddaten löschen?") },
        text = { Text("Der Skitag selbst und die Rohdaten vom Handy bleiben.") },
        confirmButton = { TextButton({ deleting = false; files[0].delete(); nav.pop() }) { Text("Löschen", color = AppColors.danger) } },
        dismissButton = { TextButton({ deleting = false }) { Text("Abbrechen") } },
    )
}

@Composable
private fun QualityCard(r: BandReport) {
    AppCard {
        SectionTitle("Wie gut sind die Daten?")
        Text(
            when (r.overall) {
                BandReport.Grade.GOOD -> "Gut. Handy und Band lassen sich zusammen auswerten."
                BandReport.Grade.FAIR -> "Brauchbar, mit Abstrichen."
                BandReport.Grade.POOR -> "Noch nicht gut genug. Der rote Punkt zeigt, woran es liegt."
            },
            fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary,
        )
        Graded("Messrate", "${rate(r.accelerationRate)} · Gyro ${rate(r.gyroscopeRate)}", r.rateGrade)
        Graded("Fehlende Zeit", Format.decimal(r.missing * 100, 1) + " %" + (r.gaps.firstOrNull()?.let { " · längste Lücke ${seconds(it.length)}" } ?: ""), r.gapGrade)
        Graded("Zeitabgleich", when {
            !r.hasPhone -> "Handydaten fehlen"
            r.sync == null -> "keine Stöße gefunden"
            r.sync!!.reliable -> "auf ± ${millis(r.sync!!.spread.coerceAtLeast(BandTuning().syncFloor))} genau"
            else -> "nicht eindeutig"
        }, r.syncGrade)
        val sync = r.sync
        if (sync != null && sync.reliable) {
            ValueRow("Verzögerung", "etwa ${millis(sync.delayMedian.coerceAtLeast(0.0))}")
            ValueRow("95 % der Pakete", "unter ${millis(sync.delayP95.coerceAtLeast(0.0))}")
            Note("Auf etwa ${millis(BandTuning().syncFloor)} genau, weil Stöße am Bein früher ankommen als an der Brust.")
        } else {
            ValueRow("Schwankung (95 %)", "unter ${millis(r.jitterP95)}")
            Note("Die Verzögerung selbst lässt sich nur mit klarem Zeitabgleich messen: am Anfang und Ende ein paarmal kräftig hüpfen.")
        }
        ValueRow("Verlorene Pakete", r.lostPackets?.let { "$it von ${r.packets + it}" } ?: "nicht messbar")
        ValueRow("Neu verbunden", "${r.reconnects}-mal")
        r.clockDrift?.let { ValueRow("Uhren laufen auseinander", "${millis(abs(it))} pro Stunde") }
        r.restG?.let { ValueRow("Band in Ruhe", Format.decimal(it, 3) + " g (soll 1)") }
        r.mountAngle?.let { a -> if (abs(a) >= 20) Note("Das Display zeigt etwa ${Format.integer(abs(a))}° zur Seite statt nach vorne. Das ist herausgerechnet.") }
        if (r.clockJumps > 0) Banner("Die Uhr des Bands ist ${r.clockJumps}-mal gesprungen. Der Vergleich stimmt nur für einen Teil der Aufnahme.")
        if (r.axesDisagree) Banner("Gyroskop und Beschleunigung des Bands passen nicht zusammen. Neigung und Drehung sind damit unbrauchbar.")
    }
}

@Composable
private fun UseCard(r: BandReport) {
    val band = r.rateGrade != BandReport.Grade.POOR && r.gapGrade != BandReport.Grade.POOR && !r.axesDisagree
    val sync = r.syncGrade != BandReport.Grade.POOR
    AppCard {
        SectionTitle("Was geht damit?")
        Use("Zehen oder Fersen belastet", if (band) null else "Messrate, Lücken oder Achsen reichen nicht")
        Use("Oberkörper gegen das Bein verdreht", if (!band) "Banddaten reichen nicht" else if (!sync) "Zeitabgleich fehlt" else null)
        Use("Wer dreht zuerst, Schultern oder Board", if (!band) "Banddaten reichen nicht" else if (!sync) "Zeitabgleich fehlt" else null)
        Use("Tipp schon während der Kurve", r.sync?.takeIf { sync }.let { s -> if (s == null) "Verzögerung unbekannt" else if (s.delayP95 > 0.3) "Verzögerung zu groß, nur Auswertung danach" else null })
        Note("Ob das Board rutscht oder auf der Kante fährt, lässt sich erst mit echten Abfahrten prüfen. Gewicht vorne oder hinten messen beide Geräte nicht.")
    }
}

@Composable
private fun Use(title: String, problem: String?) {
    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s), modifier = Modifier.padding(vertical = 2.dp)) {
        Icon(if (problem == null) Icons.Filled.Check else Icons.Filled.Close, if (problem == null) "geht" else "geht nicht", Modifier.size(20.dp),
            tint = if (problem == null) AppColors.success else AppColors.danger)
        Column {
            Text(title, fontSize = 15.sp, color = AppColors.textPrimary)
            problem?.let { Note(it) }
        }
    }
}

@Composable
private fun Comparison(result: BandResult, runs: List<Pair<Double, Double>>, flipped: Boolean, onFlip: (Boolean) -> Unit) {
    val s = result.signals
    val r = result.report
    val end = s.start + s.duration
    var run by remember { mutableStateOf<Int?>(null) }
    var menu by remember { mutableStateOf(false) }
    val (from, to) = run?.let { runs.getOrNull(it) } ?: (s.start to end)
    val section by produceState<BandSection?>(null, from, to, flipped) { value = withContext(Dispatchers.Default) { BandAnalyzer().section(s, from, to, flipped) } }
    SectionTitle("Handy und Band zusammen")
    if (runs.isNotEmpty()) Column {
        fun title(i: Int?) = i?.let { "Abfahrt ${it + 1} · ${Format.time(runs[it].first)}" } ?: "Ganze Aufnahme"
        SecondaryButton(title(run), Modifier.fillMaxWidth()) { menu = true }
        DropdownMenu(menu, { menu = false }) {
            for (i in listOf<Int?>(null) + runs.indices) DropdownMenuItem({ Text(title(i)) }, { run = i; menu = false })
        }
    }
    val sync = r.syncGrade != BandReport.Grade.POOR
    section?.let { x ->
        AppCard {
            val unsure = if (r.neutralUnsure) " (unsicher)" else ""
            ValueRow("Auf den Zehen", percent(x.forwardShare) + unsure)
            ValueRow("Auf den Fersen", percent(x.backwardShare) + unsure)
            ValueRow("Kantenwechsel", "${x.leanChanges}" + unsure)
            ValueRow("Oberkörper verdreht", if (sync && x.twistP95 != null) "meist unter ${Format.integer(x.twistP95!!)}°" else "–")
            val lead = x.upperBodyLead
            ValueRow("Dreht zuerst", when {
                !sync || lead == null -> "nicht eindeutig"
                abs(lead) < 0.1 -> "gleichzeitig"
                lead > 0 -> "Oberkörper, ${seconds(lead)} früher"
                else -> "Bein, ${seconds(-lead)} früher"
            })
            ValueRow("Stöße Brust · Bein", listOf(x.phonePeakG, x.bandPeakG).joinToString(" · ") { v -> v?.let { Format.decimal(it, 1) + " g" } ?: "–" })
            x.shakeRatio?.let { ValueRow("Rütteln am Bein", Format.decimal(it, 1) + "-mal so stark") }
            r.neutralSpread?.takeIf { r.neutralUnsure }?.let { Note("Deine ruhigen Stände lagen ${Format.integer(it)}° auseinander. So genau ist auch die Trennung von Zehen und Fersen.") }
            if (!r.hasNeutral) Note("Kein ruhiger Stand am Anfang gefunden. Null Grad ist hier nur die mittlere Haltung.")
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Zehen und Fersen vertauschen", Modifier.weight(1f), color = AppColors.textSecondary)
                Switch(flipped, onFlip)
            }
        }
    }
    var window by remember { mutableStateOf(30) }
    var position by remember(run) { mutableFloatStateOf(0f) }
    var cursor by remember { mutableStateOf<Double?>(null) }
    val length = minOf(window.toDouble(), to - from)
    val left = from + (to - from - length).coerceAtLeast(0.0) * position
    GroupPicker(window, listOf(10, 30, 60, 300).map { it to if (it < 60) "$it s" else "${it / 60} min" }, { window = it; cursor = null })
    if (to - from > length + 1) Slider(position, { position = it; cursor = null })
    val sign = if (flipped) -1f else 1f
    AppCard(padding = Spacing.m) {
        Legend()
        Chart("Stöße", "g", 1, listOf(chestColor to s.phoneG, legColor to s.bandG), s.start, s.rate, left, length, cursor) { cursor = it }
        Chart("Drehung nach links", "°/s", 0, listOf(chestColor to s.phoneTurn, legColor to s.bandTurn), s.start, s.rate, left, length, cursor) { cursor = it }
        Chart("Neigung am Bein (plus: Zehen)", "°", 0, listOf(legColor to s.lean), s.start, s.rate, left, length, cursor, sign) { cursor = it }
        Chart("Oberkörper gegen Bein verdreht", "°", 0, listOf(chestColor to s.twist), s.start, s.rate, left, length, cursor) { cursor = it }
        Note((cursor?.let { "Werte um ${Format.time(it)}, ${seconds(it - left)} nach dem linken Rand. " } ?: "Tippen oder wischen zeigt die Werte. ") +
            "Die Verdrehung gilt nur kurzfristig, weil Gyroskope mit der Zeit weglaufen.")
    }
}

@Composable
private fun Legend() {
    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
        for ((color, text) in listOf(chestColor to "Handy (Brust)", legColor to "Band (Bein)")) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            Dot(color)
            Text(text, fontSize = 13.sp, color = AppColors.textSecondary)
        }
    }
}

/** Kurven über einen Ausschnitt; je Bildpunkt kleinster und größter Wert, damit kurze Stöße nicht verschwinden. */
@Composable
private fun Chart(
    title: String, unit: String, digits: Int, series: List<Pair<Color, FloatArray>>, start: Double, rate: Double, from: Double, length: Double,
    cursor: Double?, sign: Float = 1f, onCursor: (Double) -> Unit,
) {
    val measurer = rememberTextMeasurer()
    val style = TextStyle(fontSize = 10.sp, color = AppColors.textTertiary)
    val first = ((from - start) * rate).toInt()
    val count = (length * rate).toInt().coerceAtLeast(2)
    val buckets = remember(series.map { it.second }, first, count, sign) {
        val n = minOf(300, count)
        series.map { (color, x) ->
            color to (0 until n).map { b ->
                var lo = Float.POSITIVE_INFINITY; var hi = Float.NEGATIVE_INFINITY
                for (i in first + (b.toLong() * count / n).toInt() until first + ((b + 1L) * count / n).toInt()) {
                    val v = (x.getOrNull(i) ?: Float.NaN) * sign
                    if (!v.isNaN()) { lo = minOf(lo, v); hi = maxOf(hi, v) }
                }
                if (lo > hi) null else lo to hi
            }
        }
    }
    Row(Modifier.padding(top = Spacing.s)) {
        Text("$title ($unit)", Modifier.weight(1f), style = AppText.eyebrow, color = AppColors.textSecondary)
        cursor?.let { t ->
            val i = ((t - start) * rate).toInt()
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                for ((color, x) in series) {
                    val v = x.getOrNull(i)?.takeIf { !it.isNaN() }
                    Dot(color, 8.dp)
                    Text(v?.let { Format.decimal((it * sign).toDouble(), digits) } ?: "–", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                }
            }
        }
    }
    val all = buckets.flatMap { it.second }.filterNotNull()
    if (all.isEmpty()) { Note("Hier gibt es keine Daten."); return }
    Canvas(
        Modifier.fillMaxWidth().height(110.dp)
            .pointerInput(from, length) { detectTapGestures { onCursor(timeAt(it.x, size.width, 36.dp.toPx(), from, length)) } }
            .pointerInput(from, length) { detectHorizontalDragGestures { change, _ -> onCursor(timeAt(change.position.x, size.width, 36.dp.toPx(), from, length)) } },
    ) {
        val low = all.minOf { it.first }.toDouble(); val high = all.maxOf { it.second }.toDouble()
        val pad = maxOf((high - low) * 0.08, 0.05)
        val bottom = low - pad; val span = high - low + 2 * pad
        val left = 36.dp.toPx()
        val plot = size.height - 14.dp.toPx()
        fun y(v: Double) = (plot * (1 - (v - bottom) / span)).toFloat()
        fun x(t: Double) = left + ((size.width - left) * (t - from) / length).toFloat()
        val raw = span / 3
        val base = 10.0.pow(floor(log10(raw)))
        val step = base * when { raw / base <= 1 -> 1; raw / base <= 2 -> 2; raw / base <= 5 -> 5; else -> 10 }
        var tick = ceil(bottom / step) * step
        while (tick <= bottom + span) {
            drawLine(AppColors.stroke, Offset(left, y(tick)), Offset(size.width, y(tick)))
            val label = measurer.measure(Format.decimal(if (abs(tick) < step / 2) 0.0 else tick, maxOf(0, -floor(log10(step)).toInt())), style)
            drawText(label, topLeft = Offset(0f, (y(tick) - label.size.height / 2f).coerceIn(0f, maxOf(0f, plot - label.size.height))))
            tick += step
        }
        for (i in 0..2) {
            val label = measurer.measure(Format.integer(length * i / 2) + " s", style)
            drawText(label, topLeft = Offset((x(from + length * i / 2) - label.size.width / 2f).coerceIn(left, size.width - label.size.width), size.height - label.size.height))
        }
        clipRect(left, 0f, size.width, plot) {
            for ((color, points) in buckets) {
                val path = Path()
                var open = false
                points.forEachIndexed { i, p ->
                    if (p == null) { open = false; return@forEachIndexed }
                    val px = left + (size.width - left) * (i + 0.5f) / points.size
                    if (open) path.lineTo(px, y(p.first.toDouble())) else path.moveTo(px, y(p.first.toDouble()))
                    path.lineTo(px, y(p.second.toDouble()))
                    open = true
                }
                drawPath(path, color, style = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
            cursor?.let { drawLine(AppColors.textPrimary, Offset(x(it), 0f), Offset(x(it), plot), 1.dp.toPx()) }
        }
    }
}

private fun timeAt(x: Float, width: Int, left: Float, from: Double, length: Double): Double = from + length * ((x - left) / (width - left)).coerceIn(0f, 1f)

@Composable
private fun Graded(label: String, value: String, grade: BandReport.Grade) {
    val (color, icon: ImageVector) = when (grade) {
        BandReport.Grade.GOOD -> AppColors.success to Icons.Filled.Check
        BandReport.Grade.FAIR -> AppColors.textSecondary to Icons.Filled.Remove
        BandReport.Grade.POOR -> AppColors.danger to Icons.Filled.Close
    }
    Row(Modifier.fillMaxWidth().padding(vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Icon(icon, grade.title, Modifier.size(20.dp), tint = color)
        Column {
            Text("$label: ${grade.title}", fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            Text(value, fontSize = 13.sp, color = AppColors.textSecondary)
        }
    }
}

private val BandReport.Grade.title get() = when (this) { BandReport.Grade.GOOD -> "gut"; BandReport.Grade.FAIR -> "mittel"; BandReport.Grade.POOR -> "schlecht" }

@Composable
private fun Step(number: Int, text: String) = Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
    Text("$number.", fontWeight = FontWeight.Bold, color = AppColors.accentText)
    Text(text, fontSize = 14.sp, color = AppColors.textPrimary)
}

@Composable
private fun Note(text: String) = Text(text, fontSize = 13.sp, color = AppColors.textSecondary)

private fun displayName(base: String): String = base.removePrefix("Rohdaten_").split('_').let { p ->
    val day = p.getOrNull(0)?.split('-')?.reversed()?.joinToString(".")
    if (p.size == 2 && day != null) "$day, ${p[1].split('-').take(2).joinToString(":")}" else base
}
private fun rate(v: Double) = if (v <= 0) "–" else Format.integer(v) + " Hz"
private fun percent(v: Double) = Format.integer(v * 100) + " %"
private fun millis(s: Double) = if (abs(s) < 1) Format.integer(s * 1000) + " ms" else seconds(s)
private fun seconds(s: Double) = Format.decimal(s, 1) + " s"

private fun reportText(name: String, r: BandReport?): String = if (r == null) "$name: keine Auswertung möglich\n" else buildString {
    appendLine(name)
    appendLine("Dauer ${Format.integer(r.duration)} s, ${r.packets} Pakete, verloren ${r.lostPackets ?: "unbekannt"}, neu verbunden ${r.reconnects}")
    appendLine("Rate Beschleunigung ${Format.decimal(r.accelerationRate, 2)} Hz, Gyroskop ${Format.decimal(r.gyroscopeRate, 2)} Hz")
    appendLine("Fehlend ${Format.decimal(r.missing * 100, 2)} %, Lücken ${r.gaps.size}: " + r.gaps.take(20).joinToString { "${Format.time(it.time)} ${Format.decimal(it.length, 2)} s" })
    appendLine("Schwankung Median ${millis(r.jitterMedian)}, 95 % ${millis(r.jitterP95)}")
    appendLine("Abgleich " + (r.sync?.let { "Ähnlichkeit ${Format.decimal(it.correlation, 2)}, Streuung ${millis(it.spread)}, ${if (it.reliable) "eindeutig" else "nicht eindeutig"}, Verzögerung Median ${millis(it.delayMedian)}, 95 % ${millis(it.delayP95)}, ${it.windows} Fenster" } ?: "nicht möglich"))
    appendLine("Uhrendrift ${r.clockDrift?.let { millis(it) + " je Stunde" } ?: "unbekannt"}, Uhrensprünge ${r.clockJumps}")
    appendLine("Ruhe ${r.restG?.let { Format.decimal(it, 4) } ?: "–"} g, Achsen ${r.axisAgreement?.let { Format.decimal(it, 2) } ?: "–"}, Nullpunkt ${if (r.hasNeutral) "ja" else "nein"} (Stände ${r.neutralSpread?.let { Format.integer(it) + "° auseinander" } ?: "nicht vergleichbar"}), Sitz ${r.mountAngle?.let { Format.integer(it) + "°" } ?: "unbekannt"}")
}

private suspend fun share(context: Context, name: String, files: List<File>, report: BandReport?) {
    val zip = withContext(Dispatchers.IO) {
        runCatching {
            val dir = File(context.cacheDir, "share").apply { mkdirs() }
            dir.listFiles().orEmpty().filter { it.name.startsWith("Band_") }.forEach { it.delete() }   // alte Pakete, können über 100 MB haben
            File(dir, "Band_$name.zip").also { target ->
                ZipOutputStream(target.outputStream().buffered()).use { out ->
                    out.putNextEntry(ZipEntry("Bericht.txt")); out.write(reportText(name, report).toByteArray()); out.closeEntry()
                    for (f in files) if (f.exists()) { out.putNextEntry(ZipEntry(f.name)); f.inputStream().use { it.copyTo(out) }; out.closeEntry() }
                }
            }
        }.getOrNull()
    }
    if (zip == null) { android.widget.Toast.makeText(context, "Packen fehlgeschlagen. Ist genug Speicher frei?", android.widget.Toast.LENGTH_LONG).show(); return }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", zip)
    val send = Intent(Intent.ACTION_SEND).apply { type = "application/zip"; putExtra(Intent.EXTRA_STREAM, uri); addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION) }
    context.startActivity(Intent.createChooser(send, zip.name).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
