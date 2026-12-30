package com.greg.skitracker.features.coach

import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.coach.ClipExchange
import com.greg.skitracker.core.coach.ClipFile
import com.greg.skitracker.core.coach.ClockOffset
import com.greg.skitracker.core.coach.CoachEntry
import com.greg.skitracker.core.coach.HeliumException
import com.greg.skitracker.core.crew.CrewMember
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.features.profile.RiderAvatar
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

/** Entwickler → KI-Technikanalyse: Einer filmt, einer fährt, Gemini vergleicht Video und Messwerte. */
@Composable
fun CoachScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val scope = rememberCoroutineScope()
    val entries by c.coach.store.entries.collectAsState()
    val clock by c.coach.clock.collectAsState()
    val hasKey by c.coach.hasKey.collectAsState()
    var checking by remember { mutableStateOf(true) }
    var problem by remember { mutableStateOf<String?>(null) }
    var editsKey by remember { mutableStateOf(false) }
    val live by c.crewLive.state.collectAsState()
    val exchange by c.coach.exchangeState.collectAsState()
    LaunchedEffect(Unit) { c.coach.exchangeClips(force = true); c.coach.syncClock(); checking = false }
    val opener = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            try { nav.push(Screen.CoachClip(c.coach.open(uri).id)) } catch (e: CancellationException) { throw e } catch (e: Exception) {
                problem = (e as? ClipFile.Broken)?.message ?: "Die Datei lässt sich nicht öffnen."
            }
        }
    }
    var importing by remember { mutableStateOf(false) }
    val videoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            importing = true
            try { nav.push(Screen.CoachClip(c.coach.addVideo(uri).id)) } catch (e: CancellationException) { throw e } catch (e: Exception) {
                problem = (e as? HeliumException)?.message ?: "Das Video lässt sich nicht öffnen."
            } finally { importing = false }
        }
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("KI-Technikanalyse", onBack = { nav.pop() })
        PageScroll(spacing = Spacing.m) {
            Note("Zum Ausprobieren: Einer filmt, der andere fährt mit laufendem Skitag. Gemini vergleicht das Video mit den Messwerten und sagt, was schon gut ist und was du verbessern kannst.")
            if (live.friends.isEmpty()) {
                PrimaryButton("Jemanden filmen", Modifier.fillMaxWidth(), Icons.Filled.Videocam) { nav.push(Screen.CoachFilm()) }
                Note("Füge deine Freunde hinzu (Profil → Freunde), dann geht der Clip nach dem Filmen von selbst an deinen Freund.")
            } else {
                SectionTitle("Wen filmst du?")
                AppCard(padding = Spacing.m) {
                    for (f in live.friends) FriendChoice(f, Icons.Filled.Videocam) { nav.push(Screen.CoachFilm(f.id)) }
                }
                Note("Der Clip geht nach dem Filmen von selbst an deinen Freund, verschlüsselt über euren Server.")
                SecondaryButton("Jemand anderen filmen", Modifier.fillMaxWidth(), Icons.Filled.Videocam) { nav.push(Screen.CoachFilm()) }
            }
            exchange.receiving?.let { Note("Ein Clip kommt gerade an, ${(it * 100).roundToInt()} % …") }
            SecondaryButton("Clip von mir öffnen", Modifier.fillMaxWidth(), Icons.Filled.FolderOpen) { opener.launch(arrayOf("*/*")) }
            SecondaryButton(if (importing) "Video wird geladen …" else "Normales Video auswählen", Modifier.fillMaxWidth(), Icons.Filled.VideoLibrary) {
                if (!importing) videoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.VideoOnly))
            }
            Note("Ein normales Video wird ohne Messwerte ausgewertet, nur nach dem Bild. Bist du darauf mit laufendem Skitag gefahren, kannst du die Messwerte danach dazuschalten. Von längeren Videos zählt die erste Minute.")
            ClockCard(clock, checking) { checking = true; scope.launch { c.coach.syncClock(olderThan = 0.0); checking = false } }
            AppCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("Gemini-Schlüssel", fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                        Note(if (hasKey) "Eingetragen, liegt nur auf diesem Handy" else "Fehlt noch. Den braucht nur, wer die Auswertung macht.")
                    }
                    TextButton(onClick = { editsKey = true }) { Text(if (hasKey) "Ändern" else "Eintragen", color = AppColors.accentText) }
                }
            }
            SectionTitle("Clips")
            if (entries.isEmpty()) Note("Noch kein Clip.")
            else AppCard(padding = Spacing.m) { for (e in entries) ClipRow(e, exchange) { nav.push(Screen.CoachClip(e.id)) } }
            AppCard {
                SectionTitle("So geht’s")
                Step(1, "Wer fährt: im Akku-Profil „Technik“ oder „Maximal“ wählen und den Skitag starten. Sonst fehlen die Schwungdaten.")
                Step(2, "Wer filmt: hier den Freund antippen und filmen. Am besten von unten oder von der Seite, 10 bis 30 Sekunden, den Fahrer groß im Bild.")
                Step(3, "Der Clip geht von selbst an den Freund, sobald beide Netz haben. Er bekommt eine Mitteilung.")
                Step(4, "Wer gefahren ist: Clip öffnen und „Auswerten“ antippen.")
                Note("Seid ihr in der App nicht befreundet: den Clip mit „Clip schicken“ teilen, in WhatsApp als Dokument. Als normales Video ginge die Uhrzeit verloren.")
            }
        }
    }
    problem?.let { text ->
        AlertDialog({ problem = null }, { TextButton({ problem = null }) { Text("OK") } }, title = { Text("Das hat nicht geklappt") }, text = { Text(text) })
    }
    if (editsKey) KeyDialog { editsKey = false }
}

@Composable
internal fun KeyDialog(onDone: () -> Unit) {
    val context = LocalContext.current
    val c = context.container
    val hasKey by c.coach.hasKey.collectAsState()
    var key by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDone,
        confirmButton = { TextButton(enabled = key.isNotBlank(), onClick = { c.coach.setKey(key); onDone() }) { Text("Sichern") } },
        dismissButton = {
            if (hasKey) TextButton(onClick = { c.coach.setKey(null); onDone() }) { Text("Löschen", color = AppColors.danger) }
            else TextButton(onClick = onDone) { Text("Abbrechen") }
        },
        title = { Text("Gemini-Schlüssel") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Text("Den Schlüssel erstellst du in Google AI Studio mit deinem Google-Konto. Google erlaubt das erst ab 18. Er bleibt verschlüsselt auf diesem Handy.")
                TextButton(onClick = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://aistudio.google.com/apikey"))) } }) { Text("Google AI Studio öffnen", color = AppColors.accentText) }
                OutlinedTextField(key, { key = it.trim() }, label = { Text("Schlüssel") }, singleLine = true, visualTransformation = PasswordVisualTransformation())
            }
        },
    )
}

@Composable
private fun ClockCard(clock: ClockOffset?, checking: Boolean, onCheck: () -> Unit) {
    val now = System.currentTimeMillis() / 1000.0
    val fresh = clock != null && now - clock.measuredAt < 86_400
    AppCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Icon(if (fresh) Icons.Filled.Check else Icons.Filled.Schedule, null, tint = if (fresh) AppColors.success else AppColors.warning)
            Column(Modifier.weight(1f)) {
                Text(if (checking) "Uhr wird verglichen …" else if (fresh) "Uhr ist abgeglichen" else "Uhr noch nicht abgeglichen", fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                Note(
                    if (fresh) "Auf etwa ${(clock.uncertainty * 1000).roundToInt().coerceAtLeast(1)} ms genau, geprüft um ${clockTime(clock.measuredAt)}"
                    else "Braucht kurz Internet. Ohne Abgleich können Video und Messwerte verrutschen.",
                )
            }
            if (!checking) TextButton(onClick = onCheck) { Text("Prüfen", color = AppColors.accentText) }
        }
    }
}

@Composable
private fun ClipRow(e: CoachEntry, exchange: ClipExchange.State, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().pressable(onClick).padding(vertical = Spacing.s), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(clipTitle(e), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            Note(
                listOfNotNull(
                    "${e.header.duration.roundToInt()} s", if (e.plainVideo) (if (e.wantsRide) "normales Video mit Messwerten" else "normales Video") else if (e.received) "von ${e.header.filmer ?: "jemand anderem"}" else "selbst gefilmt", if (e.report != null) "ausgewertet" else null, deliveryText(e, exchange),
                ).joinToString(" · "),
            )
        }
        Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
    }
}

/** Freund zum Antippen: Kreis, Name, Symbol. */
@Composable
internal fun FriendChoice(f: CrewMember, icon: ImageVector, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().pressable(onClick).padding(vertical = Spacing.s), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        RiderAvatar(f.id, f.initial, f.color, 36.dp)
        Text(f.name, Modifier.weight(1f), fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary, maxLines = 1)
        Icon(icon, null, tint = AppColors.accentText)
    }
}

/** Wo der Clip gerade steckt; null = geht an niemanden. */
internal fun deliveryText(e: CoachEntry, exchange: ClipExchange.State): String? {
    val d = e.delivery ?: return null
    val part = exchange.sending[e.id]
    return when {
        d.sent -> "an ${d.name} geschickt"
        d.problem != null -> "nicht verschickt"
        part != null -> if (part > 0) "geht an ${d.name}, ${(part * 100).roundToInt()} %" else "geht an ${d.name} …"
        else -> "wartet, für ${d.name}"
    }
}

@Composable
internal fun Note(text: String, modifier: Modifier = Modifier) = Text(text, modifier, style = MaterialTheme.typography.bodyMedium, color = AppColors.textSecondary)

@Composable
private fun Step(number: Int, text: String) = Row(Modifier.padding(vertical = Spacing.xs), horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
    Text("$number.", fontWeight = FontWeight.Bold, color = AppColors.accentText)
    Text(text, style = MaterialTheme.typography.bodyMedium, color = AppColors.textPrimary)
}

private fun zoned(t: Double) = Instant.ofEpochMilli((t * 1000).toLong()).atZone(ZoneId.systemDefault())
private fun clockTime(t: Double) = DateTimeFormatter.ofPattern("HH:mm", Locale.GERMANY).format(zoned(t))
internal fun clipTitle(e: CoachEntry): String = DateTimeFormatter.ofPattern("d. MMMM, HH:mm", Locale.GERMANY).format(zoned(e.header.start)) + " Uhr"
internal fun recordedText(t: Double): String = DateTimeFormatter.ofPattern("d. MMMM 'um' HH:mm:ss", Locale.GERMANY).format(zoned(t))
