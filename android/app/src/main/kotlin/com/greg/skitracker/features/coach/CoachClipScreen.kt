package com.greg.skitracker.features.coach

import androidx.annotation.OptIn
import androidx.compose.foundation.Image
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.School
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.ThumbDown
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.ui.PlayerView
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.coach.ClipExchange
import com.greg.skitracker.core.coach.ClipPost
import com.greg.skitracker.core.coach.CoachContext
import com.greg.skitracker.core.coach.CoachEntry
import com.greg.skitracker.core.coach.CoachPoint
import com.greg.skitracker.core.coach.CoachReport
import com.greg.skitracker.core.coach.RideData
import com.greg.skitracker.core.crew.CrewMember
import com.greg.skitracker.core.learn.SnowboardCourse
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.infrastructure.CoachService
import com.greg.skitracker.infrastructure.CoachVideo
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale
import kotlin.math.roundToInt

/** Ein Clip: Video, passende Abfahrt, Angaben, Auswertung. */
@OptIn(UnstableApi::class)
@Composable
fun CoachClipScreen(id: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val scope = rememberCoroutineScope()
    val entries by c.coach.store.entries.collectAsState()
    val clock by c.coach.clock.collectAsState()
    val states by c.coach.states.collectAsState()
    val hasKey by c.coach.hasKey.collectAsState()
    val entry = entries.firstOrNull { it.id == id }
    LaunchedEffect(Unit) { c.coach.syncClock() }

    var searching by remember(id) { mutableStateOf(true) }
    val ride by produceState<CoachService.Ride?>(null, entry?.id, clock, entry?.wantsRide) {
        entry ?: return@produceState
        value = null
        searching = true
        value = c.coach.ride(entry)
        searching = false
    }
    var shift by remember(id) { mutableFloatStateOf(entry?.shift?.toFloat() ?: 0f) }
    val data = remember(ride, shift, clock, entry?.header) { entry?.let { e -> ride?.data(c.coach.startHere(e.copy(shift = shift.toDouble())), e.header) } }

    var time by remember(id) { mutableDoubleStateOf(0.0) }
    var speed by remember(id) { mutableFloatStateOf(1f) }
    val player = remember(id) {
        ExoPlayer.Builder(context).build().apply {
            setMediaItem(MediaItem.fromUri(android.net.Uri.fromFile(c.coach.store.video(id))))
            repeatMode = Player.REPEAT_MODE_ONE
            setSeekParameters(SeekParameters.EXACT)
            prepare()
        }
    }
    DisposableEffect(player) { onDispose { player.release() } }
    LaunchedEffect(player) { while (true) { time = player.currentPosition / 1000.0; delay(100) } }
    LaunchedEffect(speed) { player.setPlaybackSpeed(speed) }
    var deletes by remember { mutableStateOf(false) }
    var editsKey by remember { mutableStateOf(false) }
    var choosesFriend by remember { mutableStateOf(false) }
    val live by c.crewLive.state.collectAsState()
    val exchange by c.coach.exchangeState.collectAsState()

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(entry?.let { clipTitle(it) } ?: "Clip", onBack = { nav.pop() }) {
            if (entry != null) {
                if (!entry.plainVideo) IconButton(onClick = { scope.launch { runCatching { c.coach.share(entry) } } }) { Icon(Icons.Filled.Share, "Clip schicken", tint = AppColors.accentText) }
                IconButton(onClick = { deletes = true }) { Icon(Icons.Filled.Delete, "Clip löschen", tint = AppColors.accentText) }
            }
        }
        if (entry == null) return@Column
        PageScroll(spacing = Spacing.m) {
            AndroidView({ PlayerView(it).apply { this.player = player; setShowNextButton(false); setShowPreviousButton(false) } }, Modifier.fillMaxWidth().height(300.dp))
            GroupPicker(speed, listOf(0.25f to "¼ Tempo", 0.5f to "½ Tempo", 1f to "Normal"), { speed = it })
            data?.takeIf { it.points.isNotEmpty() }?.let { Text(it.bar(time), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary) }
            if (!entry.received && !entry.plainVideo) DeliveryCard(entry, exchange, live.friends, onSend = { choosesFriend = true }) { c.coach.exchangeClips(force = true) }
            val report = entry.report
            if (report != null) {
                ReportView(entry, report) { t -> player.seekTo((maxOf(0.0, t - 0.5) * 1000).toLong()); player.play() }
                entry.data?.let { MeasuredCard(it, entry.header.duration) }
            }
            if (entry.plainVideo) TrackingSwitch(entry) { on -> c.coach.store.update(id) { it.copy(usesTracking = on) } }
            if (entry.wantsRide) RideCard(entry, ride, searching)
            if (ride != null && data != null) SyncCard(entry, shift, { shift = it }) { c.coach.store.update(id) { it.copy(shift = shift.toDouble()) } }
            AnalyzeCard(entry, ride != null, states[id], hasKey, onKey = { editsKey = true }, onCancel = { c.coach.cancel(id) }) { chosen -> c.coach.analyze(id, chosen, ride) }
            if (ride == null && !searching && !entry.plainVideo && entry.delivery?.sent != true) SecondaryButton("Clip schicken", Modifier.fillMaxWidth(), Icons.Filled.Share) { scope.launch { runCatching { c.coach.share(entry) } } }
        }
    }
    if (editsKey) KeyDialog { editsKey = false }
    if (choosesFriend) AlertDialog(
        { choosesFriend = false }, { TextButton({ choosesFriend = false }) { Text("Abbrechen") } },
        title = { Text("Wer fährt im Clip?") },
        text = { Column { for (f in live.friends) FriendChoice(f, Icons.AutoMirrored.Filled.Send) { choosesFriend = false; c.coach.send(id, f.id) } } },
    )
    if (deletes) AlertDialog(
        { deletes = false }, { TextButton({ deletes = false; nav.pop(); c.coach.delete(id) }) { Text("Löschen", color = AppColors.danger) } },
        dismissButton = { TextButton({ deletes = false }) { Text("Abbrechen") } },
        title = { Text("Clip löschen?") }, text = { Text("Das Video und die Auswertung sind dann auf diesem Handy weg.") },
    )
}

/** Clip geht von selbst über die Crew: Stand, oder nachträglich jemanden wählen. */
@Composable
private fun DeliveryCard(entry: CoachEntry, exchange: ClipExchange.State, friends: List<CrewMember>, onSend: () -> Unit, onRetry: () -> Unit) {
    val d = entry.delivery
    if (d == null) {
        if (friends.isNotEmpty()) PrimaryButton("An einen Freund schicken", Modifier.fillMaxWidth(), Icons.AutoMirrored.Filled.Send, onClick = onSend)
        return
    }
    val part = exchange.sending[entry.id]
    AppCard {
        Text(
            when {
                d.sent -> "An ${d.name} geschickt"
                d.problem != null -> "Nicht verschickt"
                part != null -> "Geht gerade an ${d.name}"
                else -> "Wartet noch, für ${d.name}"
            },
            fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary,
        )
        when {
            d.sent -> Note("Der Clip kommt von selbst an, sobald ${d.name} Skitracker offen hat oder einen Skitag aufzeichnet und Netz hat.")
            d.problem != null -> Note(d.problem!!)
            part != null -> {
                LinearProgressIndicator({ part.toFloat() }, Modifier.fillMaxWidth().padding(vertical = Spacing.xs))
                Note(if (part > 0) "${(part * 100).roundToInt()} %" else "Das Video wird verkleinert …")
            }
            else -> Note(
                when (exchange.waitingFor) {
                    ClipPost.Problem.OFFLINE -> "Gerade kein Netz. Es geht von selbst weiter."
                    ClipPost.Problem.UNSUPPORTED -> "Der Crew-Server kann noch keine Clips. Es geht von selbst weiter, sobald er aktualisiert ist. Bis dahin kannst du den Clip oben teilen."
                    ClipPost.Problem.FULL -> "Auf dem Crew-Server warten zu viele Clips. Es geht weiter, sobald deine Freunde ihre abgeholt haben."
                    null -> "Gleich geht es los."
                    else -> "Der Crew-Server antwortet gerade nicht richtig. Es wird von selbst weiter versucht."
                },
            )
        }
        if (part == null) Row {
            if (d.isWaiting && exchange.waitingFor != null) TextButton(onClick = onRetry) { Text("Jetzt versuchen", color = AppColors.accentText) }
            if (friends.isNotEmpty()) TextButton(onClick = onSend) { Text("Jemand anderem schicken", color = AppColors.accentText) }
        }
    }
}

@Composable
private fun RideCard(entry: CoachEntry, ride: CoachService.Ride?, searching: Boolean) = AppCard {
    Text(if (searching) "Passende Abfahrt wird gesucht …" else ride?.title ?: "Keine passende Abfahrt auf diesem Handy", fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
    when {
        searching -> {}
        ride == null && entry.plainVideo -> Note("Zur Aufnahmezeit hat dieses Handy keine Abfahrt aufgezeichnet. Ausgewertet wird dann nur das Bild.")
        ride == null -> Note((if (entry.delivery != null) "Die Messwerte hat ${entry.delivery?.name}." else "Schick den Clip dem, der gefahren ist.") + " Auswerten geht auch hier, dann aber nur mit dem Video und ohne Messwerte.")
        !ride.hasTurns -> Note("Nur das Tempo ist da, keine Schwungdaten. Dafür braucht es beim Fahren das Akku-Profil „Technik“ oder „Maximal“. Läuft der Skitag noch, kommen die Schwünge meist erst im Lift dazu.")
        else -> ride.piste?.let { Note(it) }
    }
    if (entry.plainVideo) {
        if (ride != null) Note("Die Uhrzeit im Video kann etwas danebenliegen. Prüf unten, ob Video und Messwerte zusammenpassen.")
    } else if (!searching && entry.header.uncertainty == null) Note("Die Uhr des filmenden Handys war nicht abgeglichen. Prüf unten, ob Video und Messwerte zusammenpassen.")
}

/** Normales Video: Messwerte nur auf Wunsch, denn oft fährt darauf jemand anderer. */
@Composable
private fun TrackingSwitch(entry: CoachEntry, onChange: (Boolean) -> Unit) = AppCard {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Column(Modifier.weight(1f)) {
            Text("Meine Messwerte dazunehmen", fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            Note(entry.recordedAt?.let { "Aufgenommen am ${recordedText(it)}. Nur einschalten, wenn du selbst im Video fährst." } ?: "In diesem Video steht keine Aufnahmezeit. Es wird nur nach dem Bild ausgewertet.")
        }
        Switch(entry.wantsRide, onChange, enabled = entry.recordedAt != null, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.cobalt))
    }
}

@Composable
private fun SyncCard(entry: CoachEntry, shift: Float, onChange: (Float) -> Unit, onDone: () -> Unit) = AppCard {
    Row {
        Text("Passt der Schwung zum Bild?", Modifier.weight(1f), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
        Text(String.format(Locale.GERMANY, "%+.1f s", shift), color = AppColors.textSecondary)
    }
    Note("Lass das Video langsam laufen und vergleiche es mit der Zeile darunter. Schieb nach rechts, wenn die Messwerte zu früh kommen.")
    Slider(shift, { onChange((it * 10).roundToInt() / 10f) }, valueRange = if (entry.plainVideo) -10f..10f else -3f..3f, onValueChangeFinished = onDone)
    if (entry.report != null && kotlin.math.abs(shift - entry.shift.toFloat()) > 0.01f) Note("Danach noch einmal auswerten.")
}

@Composable
private fun AnalyzeCard(entry: CoachEntry, hasRide: Boolean, state: CoachService.State?, hasKey: Boolean, onKey: () -> Unit, onCancel: () -> Unit, onStart: (CoachContext) -> Unit) {
    val c = LocalContext.current.container
    val before = remember(entry.id) { entry.context ?: c.coach.lastContext }
    var snowboard by remember(entry.id) { mutableStateOf(before.snowboard) }
    var regular by remember(entry.id) { mutableStateOf(before.regular) }
    var level by remember(entry.id) { mutableStateOf(before.level) }
    var snow by remember(entry.id) { mutableStateOf(before.snow) }
    var note by remember(entry.id) { mutableStateOf(before.note) }
    SectionTitle(if (entry.report == null) "Auswerten" else "Noch einmal auswerten")
    if (state is CoachService.State.Running) {
        val view = LocalView.current
        DisposableEffect(view) { view.keepScreenOn = true; onDispose { view.keepScreenOn = false } }
        AppCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                CircularProgressIndicator(Modifier.size(28.dp))
                Text(state.text, Modifier.weight(1f), color = AppColors.textPrimary)
                TextButton(onClick = onCancel) { Text("Abbrechen", color = AppColors.accentText) }
            }
            Note("Lass die App so lange offen.")
        }
        return
    }
    (state as? CoachService.State.Failed)?.let { Banner(it.message) }
    AppCard {
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            GroupPicker(snowboard, listOf(true to "Snowboard", false to "Ski"), { snowboard = it })
            if (snowboard) GroupPicker(regular, listOf(true to "Links vorne", false to "Rechts vorne"), { regular = it })
            GroupPicker(level, CoachContext.LEVELS.map { it to it }, { level = it })
            GroupPicker(snow, CoachContext.SNOW.map { it to it }, { snow = if (snow == it) null else it })
            OutlinedTextField(note, { note = it.take(CoachContext.MAX_NOTE) }, Modifier.fillMaxWidth(), label = { Text("Was probierst du gerade?") }, placeholder = { Text("z. B. Ich probiere gerade zu carven") })
        }
    }
    if (hasKey) PrimaryButton("Auswerten", Modifier.fillMaxWidth(), Icons.Filled.AutoAwesome) { onStart(CoachContext(snowboard, regular, level, snow, note.trim())) }
    else PrimaryButton("Gemini-Schlüssel eintragen", Modifier.fillMaxWidth(), Icons.Filled.AutoAwesome) { onKey() }
    Note((if (entry.plainVideo && !hasRide) "Das Video (ohne Ton) und deine Angaben gehen dafür an Google. Es gibt keine Messwerte dazu, Gemini urteilt nur nach dem Bild." else "Video, Schwungdaten, Piste und Notiz gehen dafür an Google, dein genauer Standort nicht.") + " Skitracker löscht das Video dort gleich nach der Auswertung.")
}

@Composable
private fun ReportView(entry: CoachEntry, report: CoachReport, onJump: (Double) -> Unit) {
    val c = LocalContext.current.container
    AppCard(fill = AppColors.cobaltSoft) { Text(report.summary, style = AppText.headline, color = AppColors.textPrimary) }
    if (report.visibility == "poor") Banner("Man sieht dich im Video kaum. Nimm die Tipps nur als Vermutung und filmt beim nächsten Mal näher.")
    fun vote(p: CoachPoint, yes: Boolean) = c.coach.store.update(entry.id) { e -> e.copy(feedback = if (e.feedback[p.title] == yes) e.feedback - p.title else e.feedback + (p.title to yes)) }
    if (report.mistakes.isNotEmpty()) {
        SectionTitle("Daran arbeiten")
        report.mistakes.forEach { p -> PointCard(p, entry.feedback[p.title], onJump) { vote(p, it) } }
    }
    if (report.positives.isNotEmpty()) {
        SectionTitle("Das klappt schon")
        report.positives.forEach { p -> PointCard(p, entry.feedback[p.title], onJump) { vote(p, it) } }
    }
    if (report.nextRun.isNotBlank()) AppCard {
        SectionTitle("Bei der nächsten Abfahrt")
        Text(report.nextRun, color = AppColors.textPrimary)
    }
    if (report.notVisible.isNotEmpty()) Note("Nicht zu erkennen: " + report.notVisible.joinToString(", "))
    Note("Die KI kann sich irren und ersetzt keinen Lehrer.")
}

@Composable
private fun PointCard(p: CoachPoint, vote: Boolean?, onJump: (Double) -> Unit, onVote: (Boolean) -> Unit) = AppCard {
    val nav = navigator
    Text(p.title, style = AppText.headline, color = AppColors.textPrimary)
    Text(p.detail, color = AppColors.textPrimary)
    p.tip?.takeIf { it.isNotBlank() }?.let { Text(it, Modifier.padding(top = Spacing.xs), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary) }
    if (p.times.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState())) {
        for (t in p.times) TextButton(onClick = { onJump(t) }) {
            Icon(Icons.Filled.PlayArrow, null, tint = AppColors.accentText)
            Text(String.format(Locale.GERMANY, "%.1f s", t), color = AppColors.accentText)
        }
    }
    p.drill?.let { SnowboardCourse.drill(it) }?.let { drill ->
        TextButton(onClick = { nav.push(Screen.SnowboardDrill(drill.id)) }) {
            Icon(Icons.Filled.School, null, Modifier.padding(end = Spacing.xs), tint = AppColors.accentText)
            Text("Übung: ${drill.title}", color = AppColors.accentText)
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("${p.evidenceText}, ${p.confidenceText}", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
        Text("Stimmt das?", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
        IconButton(onClick = { onVote(true) }) { Icon(Icons.Filled.ThumbUp, "Stimmt", Modifier.size(20.dp), tint = if (vote == true) AppColors.success else AppColors.quiet) }
        IconButton(onClick = { onVote(false) }) { Icon(Icons.Filled.ThumbDown, "Stimmt nicht", Modifier.size(20.dp), tint = if (vote == false) AppColors.danger else AppColors.quiet) }
    }
}

/** Was die App selbst gemessen hat, getrennt vom Urteil der KI. */
@Composable
private fun MeasuredCard(data: RideData, duration: Double) {
    if (data.points.size < 2) return
    val chart = remember(data) { CoachVideo.chart(data, duration)?.asImageBitmap() }
    SectionTitle("Von der App gemessen")
    AppCard {
        chart?.let { Image(it, "Tempo und Kurvenlage über die Zeit", Modifier.fillMaxWidth()) }
        val good = data.turns.filter { !it.uncertain }
        if (data.turns.isNotEmpty()) ValueRow("Schwünge im Video", "${data.turns.size}")
        if (good.isNotEmpty()) {
            ValueRow("Kurvenlage im Schnitt", "${good.map { it.lean }.average().roundToInt()}°")
            for ((name, side) in listOf("links" to true, "rechts" to false)) good.filter { it.left == side }.takeIf { it.isNotEmpty() }?.let { s -> ValueRow("Kurvenlage $name", "${s.map { it.lean }.average().roundToInt()}°") }
        }
        data.points.filter { it.t in 0.0..duration }.maxOfOrNull { it.speed }?.let { ValueRow("Höchstes Tempo", "${it.roundToInt()} km/h") }
    }
}
