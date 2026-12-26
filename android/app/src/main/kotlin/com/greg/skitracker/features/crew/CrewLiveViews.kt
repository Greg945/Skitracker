package com.greg.skitracker.features.crew

import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.PersonRemove
import androidx.compose.material.icons.filled.QrCode
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.MainActivity
import com.greg.skitracker.app.container
import com.greg.skitracker.core.crew.CrewInvite
import com.greg.skitracker.core.crew.CrewLive
import com.greg.skitracker.core.crew.CrewMember
import com.greg.skitracker.core.crew.QrCode
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.FoldCard
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.profile.AvatarSticker
import kotlinx.coroutines.launch

/** Live-Crew oben auf der Crew-Seite (wie `CrewLiveSection`): einladen, wer ist wo, unsichtbar, verlassen. */
@Composable
fun CrewLiveSection() {
    val context = LocalContext.current
    val c = context.container
    val live by c.crewLive.state.collectAsState()
    val scope = rememberCoroutineScope()
    val nav = com.greg.skitracker.app.navigator
    var inviting by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<CrewMember?>(null) }
    var message by remember { mutableStateOf<String?>(null) }

    fun run(action: suspend () -> Unit) {
        message = null
        scope.launch { try { action() } catch (e: CrewLive.Failure) { message = e.problem.text } }
    }

    fun paste() {
        val clip = (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).primaryClip
        val text = clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString() ?: ""
        message = if (c.crewLive.open(text)) null else "In der Zwischenablage ist keine Einladung. Kopiere zuerst den ganzen Link."
    }

    Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
        if (live.isMember) {
            AppCard(padding = Spacing.m) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    Text(if (live.isOffline) "Kein Netz, letzter Stand" else "Live", Modifier.weight(1f), style = AppText.eyebrow, color = AppColors.textSecondary)
                    RoundIconButton(Icons.Filled.ContentPaste, "Einladung einfügen", { paste() }, size = 36.dp)
                    RoundIconButton(Icons.AutoMirrored.Filled.Logout, "Crew verlassen", { leaving = true }, tint = AppColors.danger, size = 36.dp)
                }
                if (live.friends.isEmpty()) Note("Noch bist du allein. Zeig den QR-Code oder schick den Link.")
                for (f in live.friends) {
                    if (f.id != live.friends.first().id) HorizontalDivider(color = AppColors.stroke)
                    FriendRow(f, live, onRemove = { removing = f }, onShow = { c.router.tab = AppTab.Today }, onOpen = { nav.push(com.greg.skitracker.app.Screen.FriendProfile(f.id)) }, onGuide = { p -> c.router.guide(com.greg.skitracker.core.routing.NavigationService.Goal.Point(p, f.name)) })
                }
            }
        } else {
            AppCard(fill = AppColors.cobaltSoft) {
                Text("Wo sind die anderen?", style = AppText.title, color = AppColors.textPrimary)
                Note("Lade deine Freunde ein, dann seht ihr euch gegenseitig live auf der Karte und im Pistenplan. Ohne Konto, mit iPhone und Android.")
            }
        }
        // Mit Freunden sind Treffpunkt und Einladen gleich wichtig, ohne zählt nur das Einladen.
        if (live.isMember && live.friends.isNotEmpty() && live.meetingPoint == null) {
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                MeetingPointButton("Treffpunkt", Modifier.weight(1f))
                SecondaryButton("Einladen", Modifier.weight(1f), Icons.Filled.QrCode) { inviting = true }
            }
        } else {
            if (live.meetingPoint != null) MeetingPointCard()
            if (live.friends.isNotEmpty()) SecondaryButton("Freund einladen", Modifier.fillMaxWidth(), Icons.Filled.QrCode) { inviting = true }
            else PrimaryButton(if (live.isMember) "Freund einladen" else "Freunde einladen", Modifier.fillMaxWidth(), Icons.Filled.QrCode) { inviting = true }
        }
        if (!live.isMember) SecondaryButton("Einladung einfügen", Modifier.fillMaxWidth(), Icons.Filled.ContentPaste) { paste() }
        (message ?: live.notice)?.let { Banner(it, AppColors.accentText, Icons.Filled.Info) }
    }

    // Beitritt, „unsichtbar“ oder Standort-Erlaubnis ändern, ob das GPS gebraucht wird.
    LaunchedEffect(live.isMember, live.isHidden) {
        if (live.isMember && !live.isHidden) (context as? MainActivity)?.requestLocationForCrew()
        c.crewLocation.update()
    }
    if (inviting) InviteDialog { inviting = false }
    if (leaving) {
        Confirm("Crew verlassen?", "Ihr seht euch dann nicht mehr auf der Karte. Zurück kommst du nur mit einer neuen Einladung.", "Verlassen", { leaving = false }) {
            run { c.crewLive.leave() }
        }
    }
    removing?.let { f -> Confirm("${f.name} entfernen?", null, "Entfernen", { removing = null }) { run { c.crewLive.remove(f) } } }
}

/** Was die Crew von dir sieht, zugeklappt, weil man es selten ändert. Ist etwas aus, steht es schon in der Zeile. */
@Composable
fun CrewSharingCard() {
    val c = LocalContext.current.container
    val live by c.crewLive.state.collectAsState()
    val crew by c.crew.state.collectAsState()
    val ratings by c.ratings.state.collectAsState()
    val demo = @Composable {
        SharingToggle("Beispielfreund Alex", "Fährt zum Ausprobieren mit", c.crew.showsDemo(live.isMember)) { c.crew.setShowDemoFriend(it) }
    }
    if (!live.isMember) {
        AppCard(padding = Spacing.m) { demo() }
        return
    }
    val summary = when {
        live.isHidden -> "Unsichtbar"
        crew.sharesStats && ratings.isShared -> "Alles"
        else -> "Teilweise"
    }
    FoldCard("Was die Crew sieht", summary) {
        SharingToggle("Meine Position", if (live.isHidden) "Du bist unsichtbar" else "Bei laufendem Skitag oder offener Karte", !live.isHidden) { c.crewLive.setHidden(!it) }
        SharingToggle("Meine Werte", "Skitage, Abfahrten, Tempo und Pisten", crew.sharesStats) { c.crew.setSharesStats(it) }
        SharingToggle("Meine Bewertungen", "Sterne, Kommentare und Zustand der Pisten", ratings.isShared) { c.ratings.setShared(it) }
        HorizontalDivider(color = AppColors.stroke)
        demo()
    }
}

@Composable
private fun SharingToggle(title: String, detail: String, isOn: Boolean, onChange: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text(detail, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        Switch(isOn, onChange, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.cobalt))
    }
}

@Composable
private fun Note(text: String) = Text(text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)

@Composable
private fun FriendRow(f: CrewMember, live: CrewLive.State, onRemove: () -> Unit, onShow: () -> Unit, onOpen: () -> Unit, onGuide: (com.greg.skitracker.core.domain.GeoPoint) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        AvatarSticker(f.initial, f.color, 36.dp)
        Column(Modifier.weight(1f).clickable(onClick = onOpen)) {
            Text(f.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
            Text(f.statusText(live.clock), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        if (live.isOwner) RoundIconButton(Icons.Filled.PersonRemove, "${f.name} entfernen", onRemove, size = 36.dp)
        f.shownPosition(live.clock)?.let { p ->
            RoundIconButton(Icons.Filled.Navigation, "Zu ${f.name} hinführen", { onGuide(p.point) }, size = 36.dp)
            RoundIconButton(Icons.Filled.Map, "${f.name} auf der Karte zeigen", onShow, size = 36.dp)
        }
    }
}

@Composable
private fun Confirm(title: String, text: String?, action: String, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = text?.let { { Text(it) } },
        confirmButton = { TextButton({ onDismiss(); onConfirm() }) { Text(action, color = AppColors.danger) } },
        dismissButton = { TextButton(onDismiss) { Text("Abbrechen") } },
        containerColor = AppColors.surface,
    )
}

/** Ganzer Bildschirm über der App. */
@Composable
private fun FullScreen(onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Column(
            Modifier.fillMaxSize().background(AppColors.page).systemBarsPadding().imePadding().verticalScroll(rememberScrollState()).padding(Spacing.l),
            verticalArrangement = Arrangement.spacedBy(Spacing.l), content = content,
        )
    }
}

/** QR-Code und Link für genau eine Person. Ist sie beigetreten, kommt gleich der nächste Code. */
@Composable
private fun InviteDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val c = context.container
    val live by c.crewLive.state.collectAsState()
    var link by remember { mutableStateOf<String?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var joined by remember { mutableStateOf<String?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    val crew by c.crew.state.collectAsState()
    val needsName = needsName(crew.myName)
    var name by remember { mutableStateOf("") }
    val known = remember { live.friends.map { it.id }.toMutableSet() }

    LaunchedEffect(attempt, needsName) {
        if (needsName) return@LaunchedEffect
        link = null
        problem = null
        try { link = c.crewLive.makeInvite().link() } catch (e: CrewLive.Failure) { problem = e.problem.text }
    }
    LaunchedEffect(live.friends) {
        val friend = live.friends.firstOrNull { it.id !in known } ?: return@LaunchedEffect
        known += live.friends.map { it.id }
        joined = "${friend.name} ist dabei! Hier ist der Code für den Nächsten."
        attempt++
    }
    DisposableEffect(Unit) {
        c.crewLive.isInviting = true
        onDispose { c.crewLive.isInviting = false }
    }
    FullScreen(onDismiss) {
        Text("Freund einladen", style = AppText.title, color = AppColors.textPrimary)
        joined?.let { Banner(it, AppColors.success, Icons.Filled.CheckCircle) }
        if (needsName) {
            NameField(name) { name = it }
            PrimaryButton("Weiter", Modifier.fillMaxWidth(), enabled = name.isNotBlank()) { c.crew.setName(name.trim()) }
        } else AppCard(fill = Color.White) {
            val url = link
            val text = problem
            Box(Modifier.fillMaxWidth().aspectRatio(1f), contentAlignment = Alignment.Center) {
                when {
                    url != null -> Image(remember(url) { qrCode(url) }, "QR-Code der Einladung", Modifier.fillMaxSize(), filterQuality = FilterQuality.None)
                    text != null -> Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        Note(text)
                        SecondaryButton("Nochmal versuchen", Modifier.fillMaxWidth()) { attempt++ }
                    }
                    else -> CircularProgressIndicator(color = AppColors.cobalt)
                }
            }
        }
        if (!needsName) Note("Mit der Kamera scannen oder den Link schicken. Gilt 24 Stunden und für eine Person.")
        link?.let { url ->
            PrimaryButton("Link schicken", Modifier.fillMaxWidth(), Icons.Filled.Share) {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, "Komm in meine Skitracker-Crew, dann sehen wir uns live auf der Piste.\n$url")
                context.startActivity(Intent.createChooser(send, "Einladung schicken"))
            }
        }
        SecondaryButton("Fertig", Modifier.fillMaxWidth()) { onDismiss() }
    }
}

/** Ein Pixel je Modul, ringsum 4 Module Rand; die Anzeige vergrößert ohne Weichzeichnen. */
private fun qrCode(text: String): ImageBitmap {
    val code = QrCode.encode(text)
    val size = code.size + 8
    val pixels = IntArray(size * size) { if (code.isDark(it % size - 4, it / size - 4)) android.graphics.Color.BLACK else android.graphics.Color.WHITE }
    return Bitmap.createBitmap(pixels, size, size, Bitmap.Config.ARGB_8888).asImageBitmap()
}

/** Noch der Standardname: Auf der Karte der Freunde hießen sonst alle „Ich“. */
private fun needsName(name: String) = name.isBlank() || name.trim() == "Ich"

/** So heißt du auf der Karte der anderen. */
@Composable
private fun NameField(name: String, onChange: (String) -> Unit) = AppCard {
    Text("Dein Name (so sehen dich die anderen)", style = AppText.eyebrow, color = AppColors.textSecondary)
    BasicTextField(
        name, onChange, singleLine = true, textStyle = AppText.title.copy(color = AppColors.textPrimary),
        modifier = Modifier.fillMaxWidth().background(AppColors.gradient(AppColors.field), RoundedCornerShape(Radius.s)).padding(Spacing.s),
    )
}

/** Zeigt die Nachfrage, sobald ein Einladungslink geöffnet wurde. */
@Composable
fun CrewJoinHost() {
    val live by LocalContext.current.container.crewLive.state.collectAsState()
    live.pendingInvite?.let { JoinDialog(it, live.isMember) }
}

/** Erst mit „Beitreten“ wird etwas geteilt. */
@Composable
private fun JoinDialog(invite: CrewInvite, switching: Boolean) {
    val c = LocalContext.current.container
    val scope = rememberCoroutineScope()
    val crew by c.crew.state.collectAsState()
    var name by remember { mutableStateOf(if (needsName(crew.myName)) "" else crew.myName) }
    var joining by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    FullScreen({ if (!joining) c.crewLive.dismissInvite() }) {
        Text("Komm in die Crew", style = AppText.title, color = AppColors.textPrimary)
        Note("Alle in der Crew sehen dann deinen Namen und deine Position, solange dein Skitag läuft oder du die Karte offen hast. Du siehst ihre. Ausschalten geht jederzeit.")
        NameField(name) { name = it }
        if (switching) Banner("Du verlässt dafür deine jetzige Crew.", AppColors.accentText, icon = Icons.Filled.Info)
        problem?.let { Banner(it, AppColors.accentText, icon = Icons.Filled.Info) }
        PrimaryButton(if (joining) "Einen Moment …" else "Beitreten", Modifier.fillMaxWidth(), Icons.Filled.PersonAdd, enabled = !joining && name.isNotBlank()) {
            joining = true
            problem = null
            c.crew.setName(name.trim())
            scope.launch {
                try {
                    c.crewLive.join(invite)
                    c.crewLive.dismissInvite()
                } catch (e: CrewLive.Failure) {
                    problem = e.problem.text
                } finally {
                    joining = false
                }
            }
        }
        SecondaryButton("Nicht jetzt", Modifier.fillMaxWidth()) { c.crewLive.dismissInvite() }
    }
}
