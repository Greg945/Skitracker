package com.greg.skitracker.features.profile

import androidx.compose.runtime.saveable.rememberSaveable
import com.greg.skitracker.app.navigator
import com.greg.skitracker.app.Screen
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.CallMade
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.DownhillSkiing
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.Gesture
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.MilitaryTech
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.SouthEast
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Straighten
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.MountainPage
import com.greg.skitracker.app.ProfilePage
import com.greg.skitracker.app.container
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.analysis.TechniqueTotals
import com.greg.skitracker.core.analysis.nextMilestone
import com.greg.skitracker.core.crew.CrewRider
import com.greg.skitracker.core.crew.CrewStats
import com.greg.skitracker.core.crew.CrewRanking
import com.greg.skitracker.core.crew.CrewStore
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.crew.HeadToHead
import com.greg.skitracker.core.store.SeasonTotals
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.MiniChart
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PercentRing
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.Sticker
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.TabHeader
import com.greg.skitracker.designsystem.TabOption
import com.greg.skitracker.designsystem.TileGrid
import com.greg.skitracker.designsystem.hexColor
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.features.crew.FriendsSection
import com.greg.skitracker.features.crew.FriendSharingCard
import com.greg.skitracker.features.history.rememberSeasonTotals
import com.greg.skitracker.features.history.rememberTechniqueTotals
import com.greg.skitracker.features.history.shortDate
import com.greg.skitracker.features.settings.SettingsScreen
import com.greg.skitracker.infrastructure.ProfilePhoto
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Profil (wie `ProfileView.swift`): du selbst (Avatar, Summen, Bestwerte), deine Freunde (Rangliste,
 * Kopf an Kopf), Abzeichen und die Einstellungen, je als Unter-Tab.
 */
@Composable
fun ProfileScreen() {
    val c = LocalContext.current.container
    val router = c.router
    val crew by c.crew.state.collectAsState()
    val all by c.store.days.collectAsState()
    val totals = rememberSeasonTotals(router.seasonFilter)
    val technique = rememberTechniqueTotals(router.seasonFilter)
    val nav = navigator
    Column(Modifier.fillMaxSize()) {
        TabHeader(
            "Profil", router.profilePage,
            listOf(
                TabOption(ProfilePage.ME, "Ich", Icons.Filled.Person),
                TabOption(ProfilePage.FRIENDS, "Freunde", Icons.Filled.Groups),
            ),
            { router.profilePage = it }, subtitle = crew.myName,
        ) { RoundIconButton(Icons.Filled.Settings, "Einstellungen", { nav.push(Screen.Settings) }, size = 40.dp) }
        when (router.profilePage) {
            ProfilePage.ME -> MePage(totals, technique, all.filter { !it.isActive })
            ProfilePage.FRIENDS -> FriendsPage()
        }
    }
}

/** Runder Sticker mit Anfangsbuchstabe in der Farbe des Fahrers, oder mit seinem Bild. */
@Composable
fun AvatarSticker(initial: String, color: String, size: Dp = 44.dp, ring: Color? = null, photo: ImageBitmap? = null) {
    val off = 2.5.dp
    Box(Modifier.size(size + off)) {
        Box(Modifier.offset(off, off).size(size).background(AppColors.hardShadow, CircleShape))
        Box(
            Modifier.size(size).background(hexColor(color), CircleShape).border(if (ring == null) Sticker.border else 3.dp, ring ?: AppColors.outline, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (photo == null) Text(initial, color = Color.White, fontSize = (size.value * 0.42f).sp, fontWeight = FontWeight.ExtraBold)
            // Innerhalb des Rands, damit er sichtbar bleibt
            else Image(photo, null, Modifier.fillMaxSize().padding(if (ring == null) Sticker.border else 3.dp).clip(CircleShape), contentScale = ContentScale.Crop)
        }
    }
}

/** Avatar eines Fahrers mit seinem Profilbild, sonst mit Anfangsbuchstabe. [id] = Freund oder [CrewRider.ME]. */
@Composable
fun RiderAvatar(id: String, initial: String, color: String, size: Dp) {
    val c = LocalContext.current.container
    val mine by c.profilePhoto.image.collectAsState()
    val live by c.crewLive.state.collectAsState()
    val version = live.photoVersion(id)
    val photo by produceState<ImageBitmap?>(null, id, version) {
        value = if (version == null) null else withContext(Dispatchers.IO) { c.crewLive.photoFile(id)?.let(ProfilePhoto::decode) }
    }
    AvatarSticker(initial, color, size, photo = if (id == CrewRider.ME) mine else photo)
}

/** Dein großer Avatar: Antippen wählt ein Bild aus der Galerie (System-Auswahl, ohne Berechtigung). */
@Composable
private fun MyPhotoAvatar(initial: String, color: String, onProblem: (String?) -> Unit) {
    val c = LocalContext.current.container
    val photo by c.profilePhoto.image.collectAsState()
    val scope = rememberCoroutineScope()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            onProblem(null)
            try { c.profilePhoto.set(uri) } catch (e: CancellationException) { throw e } catch (_: Exception) { onProblem("Das Bild lässt sich nicht öffnen.") }
        }
    }
    Box(
        Modifier.semantics(mergeDescendants = true) { contentDescription = if (photo == null) "Profilbild wählen" else "Profilbild ändern" }
            .pressable { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
    ) {
        AvatarSticker(initial, color, 72.dp, ring = AppColors.onAccent, photo = photo)
        Box(
            Modifier.align(Alignment.BottomEnd).size(26.dp).background(AppColors.surface, CircleShape).border(Sticker.border, AppColors.outline, CircleShape),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Filled.PhotoCamera, null, tint = AppColors.ink, modifier = Modifier.size(14.dp)) }
    }
}

internal fun percent(v: Double) = "${(v * 100).roundToInt()} %"

// MARK: Ich

@Composable
private fun MePage(totals: SeasonTotals?, technique: TechniqueTotals?, allDays: List<com.greg.skitracker.core.store.DayRecord>) {
    val c = LocalContext.current.container
    val crew by c.crew.state.collectAsState()
    val days = totals?.days ?: 0
    val topSpeed = totals?.records?.entry(RecordBook.Entry.Kind.TOP_SPEED)?.value ?: 0.0
    var editing by remember { mutableStateOf(false) }
    var photoProblem by remember { mutableStateOf<String?>(null) }
    val photo by c.profilePhoto.image.collectAsState()
    var name by remember(crew.myName) { mutableStateOf(crew.myName) }
    PageScroll {
        com.greg.skitracker.features.history.SeasonPicker(allDays)
        AppCard(fill = AppColors.cobalt) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                // Weißer Ring: Die Farbe ist wählbar, auch Gletscherblau.
                MyPhotoAvatar(crew.myName.firstOrNull()?.uppercase() ?: "?", crew.myColor) { photoProblem = it }
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
                    if (editing) {
                        BasicTextField(
                            name, { name = it }, singleLine = true,
                            textStyle = AppText.title.copy(color = AppColors.textPrimary),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                            keyboardActions = KeyboardActions(onDone = { c.crew.setName(name.trim().ifEmpty { "Ich" }); editing = false }),
                            modifier = Modifier.fillMaxWidth().background(AppColors.gradient(AppColors.field), RoundedCornerShape(Radius.s)).padding(Spacing.s),
                        )
                    } else {
                        Row(Modifier.pressable { editing = true }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                            Text(crew.myName, style = AppText.title, color = AppColors.onAccent)
                            Icon(Icons.Filled.Edit, "Name und Farbe ändern", tint = AppColors.onAccent, modifier = Modifier.size(14.dp))
                        }
                    }
                    Text(if (days == 1) "1 Skitag diesen Winter" else "$days Skitage diesen Winter", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.onAccent)
                }
            }
            if (editing) {
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    for (hex in CrewStore.PALETTE) {
                        val selected = hex == crew.myColor
                        val scale by animateFloatAsState(if (selected) 1.15f else 1f, label = "color")
                        Box(
                            Modifier.size(28.dp).scale(scale).background(hexColor(hex), CircleShape)
                                .border(if (selected) 3.dp else 1.dp, AppColors.onAccent, CircleShape).pressable { c.crew.setColor(hex) },
                        )
                    }
                }
                if (photo != null) SecondaryButton("Profilbild entfernen", Modifier.fillMaxWidth(), Icons.Filled.Delete) { c.profilePhoto.remove() }
            }
        }
        photoProblem?.let { Banner(it, AppColors.danger, Icons.Filled.Info) }
        SectionTitle("Dein Winter")
        TileGrid(
            2,
            listOf(
                { m -> StatTile("Bergab", Format.altitude(totals?.descent ?: 0.0), m, icon = Icons.Filled.SouthEast, fill = AppColors.violetSoft) },
                { m -> StatTile("Strecke", Format.distance(totals?.distance ?: 0.0), m, icon = Icons.Filled.Straighten) },
                { m -> StatTile("Abfahrten", "${totals?.runs ?: 0}", m, icon = Icons.Filled.DownhillSkiing, fill = AppColors.violetSoft, chart = MiniChart.Dots(min(totals?.runs ?: 0, 14), 14)) },
                { m -> StatTile("Spitze", Format.speed(topSpeed), m, icon = Icons.Filled.Speed) },
            ),
        )
        totals?.collection?.let { collection ->
            AppCard(onClick = { c.router.tab = AppTab.Mountain; c.router.mountainPage = MountainPage.PISTES }) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
                    PercentRing(collection.progress, 72.dp, 9.dp)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                        Text("${collection.drivenCount} von ${collection.items.size} Pisten", fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                        collection.nextMilestone?.let {
                            Text("noch ${it.missing} bis ${(it.target * 100).toInt()} %", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
                        }
                    }
                    Icon(Icons.AutoMirrored.Filled.CallMade, null, tint = AppColors.ink, modifier = Modifier.size(16.dp))
                }
            }
        }
        if (technique != null && technique.hasTechnique) {
            SectionTitle("Bestwerte")
            TileGrid(
                3,
                listOf(
                    { m -> StatTile("Schwung", Format.decimal(technique.hardestTurn?.value ?: 0.0, 2), m, unit = "G") },
                    { m -> StatTile("Lage", Format.decimal(technique.deepestLean?.value ?: 0.0, 0), m, unit = "°") },
                    { m -> StatTile("Sprung", Format.decimal(technique.longestJump?.value ?: 0.0, 1), m, unit = "s") },
                ),
            )
        }
    }
}

// MARK: Freunde

@Composable
private fun FriendsPage() {
    val c = LocalContext.current.container
    val nav = navigator
    val crew by c.crew.state.collectAsState()
    val live by c.crewLive.state.collectAsState()
    var metric by rememberSaveable { mutableStateOf(HeadToHead.Metric.COMPLETION) }
    DisposableEffect(Unit) {
        c.crew.startLive()
        onDispose { c.crew.stopLive() }
    }
    val me = rememberCrewMe()
    val riders = rememberCrewRiders()
    PageScroll {
        FriendsSection()
        CrewRanking.ahead(me, riders).firstOrNull()?.let { ahead ->
            AppCard(padding = Spacing.m, fill = AppColors.markerSoft, onClick = { nav.push(Screen.FriendProfile(ahead.id)) }) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    RiderAvatar(ahead.id, ahead.initial, ahead.color, 40.dp)
                    Column(Modifier.weight(1f)) {
                        Text("${ahead.name} hat dich überholt", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
                        Text("${percent(ahead.stats?.completion ?: 0.0)} gegen deine ${percent(me.stats?.completion ?: 0.0)} der Pisten", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.ink.copy(alpha = 0.7f))
                    }
                    Box(
                        Modifier.pressable { c.router.tab = AppTab.Mountain; c.router.mountainPage = MountainPage.PISTES; c.router.showsLifts = false }
                            .background(Color.White, CircleShape).border(1.5.dp, AppColors.outline, CircleShape).padding(horizontal = Spacing.m, vertical = 7.dp),
                    ) { Text("Aufholen", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.ink) }
                }
            }
        }
        val ranked = CrewRanking.ranked(riders + me, metric)
        if (ranked.size > 1) {
            SectionTitle("Rangliste")
            GroupPicker(
                metric,
                listOf(HeadToHead.Metric.COMPLETION to "Pisten", HeadToHead.Metric.DESCENT to "Bergab", HeadToHead.Metric.TOP_SPEED to "Tempo", HeadToHead.Metric.RUNS to "Fahrten"),
                { metric = it },
            )
            LeaderboardCard(ranked, CrewRider.ME, metric) { id -> if (id != CrewRider.ME) nav.push(Screen.FriendProfile(id)) }
            if (ranked.none { it.id == CrewRider.ME }) Text(
                "Nur dieser Winter zählt. Nach deinem ersten Skitag stehst du auch hier.", fontSize = 13.sp, color = AppColors.textSecondary,
            )
        }
        riders.firstOrNull { it.isDemo }?.let { demo ->
            AppCard(padding = Spacing.m, onClick = { nav.push(Screen.FriendProfile(demo.id)) }) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    AvatarSticker(demo.initial, demo.color, 36.dp)
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                            Text(demo.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                            Box(Modifier.scale(0.85f)) { StickerChip("Beispiel", fill = AppColors.cobaltSoft) }
                        }
                        Text(demoStatus(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
                    }
                    Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
                }
            }
        }
        FriendSharingCard()
    }
}

internal fun HeadToHead.Metric.title() = when (this) {
    HeadToHead.Metric.COMPLETION -> "Pisten"
    HeadToHead.Metric.DESCENT -> "Höhenmeter"
    HeadToHead.Metric.TOP_SPEED -> "Höchsttempo"
    HeadToHead.Metric.RUNS -> "Abfahrten"
    HeadToHead.Metric.AIRTIME -> "Längster Sprung"
    HeadToHead.Metric.LEAN -> "Kurvenlage"
}

internal fun HeadToHead.Metric.format(v: Double) = when (this) {
    HeadToHead.Metric.COMPLETION -> percent(v)
    HeadToHead.Metric.DESCENT -> Format.altitude(v)
    HeadToHead.Metric.TOP_SPEED -> Format.speed(v)
    HeadToHead.Metric.RUNS -> "${v.toInt()}"
    HeadToHead.Metric.AIRTIME -> Format.decimal(v, 1) + " s"
    HeadToHead.Metric.LEAN -> "${v.roundToInt()}°"
}

/** Kopf an Kopf: Punktestand oben, je Wert ein Balken zur Seite des Führenden. */
@Composable
internal fun HeadToHeadCard(me: CrewRider, mine: CrewStats, friend: CrewRider, theirs: CrewStats) {
    val h2h = HeadToHead(mine, theirs)
    AppCard {
        Text("Kopf an Kopf", style = AppText.eyebrow, color = AppColors.textSecondary)
        Row(verticalAlignment = Alignment.CenterVertically) {
            RiderAvatar(me.id, me.initial, me.color, 40.dp)
            Text("Du", Modifier.padding(start = Spacing.s), fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            Text("${h2h.myScore} – ${h2h.theirScore}", fontSize = 34.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            Text(friend.name, Modifier.padding(end = Spacing.s), fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            RiderAvatar(friend.id, friend.initial, friend.color, 40.dp)
        }
        for (row in h2h.rows) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row {
                    Text(row.metric.title(), Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                    Text("${row.metric.format(row.mine)} vs ${row.metric.format(row.theirs)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                }
                val friendColor = hexColor(friend.color)
                Canvas(Modifier.fillMaxWidth().height(12.dp)) {
                    val half = size.width / 2
                    drawLine(AppColors.stroke, Offset(half, 0f), Offset(half, size.height), 2.dp.toPx())
                    val ahead = row.mineAhead ?: return@Canvas
                    val rel = min(1.0, abs(row.difference) / maxOf(abs(row.mine), abs(row.theirs), 0.0001)).toFloat()
                    val w = max(8.dp.toPx(), half * rel)
                    val h = 10.dp.toPx()
                    drawRoundRect(
                        if (ahead) AppColors.cobalt else friendColor,
                        Offset(if (ahead) half - w else half, (size.height - h) / 2), androidx.compose.ui.geometry.Size(w, h),
                        androidx.compose.ui.geometry.CornerRadius(h / 2),
                    )
                }
            }
        }
    }
}

/** Rangliste mit Podest-Farben; du bist hervorgehoben. */
@Composable
private fun LeaderboardCard(entries: List<CrewRider>, meID: String, metric: HeadToHead.Metric, onOpen: (String) -> Unit) {
    AppCard(padding = Spacing.m) {
        entries.forEachIndexed { i, card ->
            Row(
                Modifier.fillMaxWidth().pressable { onOpen(card.id) }.background(if (card.id == meID) AppColors.cobaltSoft else Color.Transparent, RoundedCornerShape(Radius.s))
                    .padding(horizontal = Spacing.s, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
            ) {
                Box(
                    Modifier.size(32.dp).background(when (i) { 0 -> AppColors.marker; 1 -> AppColors.cobalt; else -> AppColors.field }, CircleShape)
                        .border(1.5.dp, AppColors.outline, CircleShape),
                    contentAlignment = Alignment.Center,
                ) { Text("${i + 1}", fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = if (i == 1) AppColors.onAccent else AppColors.ink) }
                RiderAvatar(card.id, card.initial, card.color, 30.dp)
                Text(if (card.id == meID) "Du" else card.name, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text(metric.format(CrewRanking.value(card.stats!!, metric)), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
            }
        }
    }
}

// MARK: Abzeichen

private class Medal(val id: String, val title: String, val detail: String, val icon: ImageVector, progress: Double) {
    val progress = progress.coerceIn(0.0, 1.0)
    val tier: Int get() = when { progress >= 1 -> 3; progress >= 0.5 -> 2; progress > 0 -> 1; else -> 0 }
}

/** Abzeichen als Medaillen auf dunklem Grund (Bronze/Silber/Gold nach Fortschritt), wie ein Trophäenschrank. */
@Composable
fun BadgesPage(totals: SeasonTotals?, technique: TechniqueTotals?) {
    val medals = buildList {
        totals?.collection?.badges?.forEach { add(Medal(it.id, it.title, it.detail, Icons.Filled.EmojiEvents, if (it.achieved) 1.0 else it.progress ?: 0.0)) }
        val speed = (totals?.records?.entry(RecordBook.Entry.Kind.TOP_SPEED)?.value ?: 0.0) * 3.6
        add(Medal("speed", "Tempoteufel", "100 km/h erreichen", Icons.Filled.Bolt, speed / 100))
        add(Medal("hang", "Flugzeit", "1,0 s in der Luft", Icons.Filled.Flight, (technique?.longestJump?.value ?: 0.0) / 1.0))
        val turns = technique?.days?.maxOfOrNull { it.turns } ?: 0
        add(Medal("carve", "Carving-Maschine", "300 Schwünge an einem Tag", Icons.Filled.Gesture, turns / 300.0))
    }
    PageScroll {
        AppCard(fill = AppColors.ink) {
            Text("Hol dir Gold", style = AppText.display, color = Color.White)
            Text("Bronze, Silber und Gold für Pisten, Tempo, Sprünge und Technik", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = Color.White.copy(alpha = 0.75f))
            for (pair in medals.chunked(2)) {
                Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    for (m in pair) MedalTile(m, Modifier.weight(1f))
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
            Text("${medals.count { it.tier == 3 }} von ${medals.size} in Gold", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.marker)
        }
    }
}

@Composable
private fun MedalTile(medal: Medal, modifier: Modifier) {
    var flipped by remember { mutableStateOf(false) }
    val rotation by animateFloatAsState(if (flipped) 360f else 0f, label = "flip")
    val tierColor = when (medal.tier) { 3 -> Color(0xFFE8B931); 2 -> Color(0xFFC9CED6); 1 -> Color(0xFFC27C4A); else -> Color(0xFF3B342C) }
    val sides = medal.id.length % 3 + 5
    val shape = RoundedCornerShape(Radius.m)
    Column(
        modifier.pressable { flipped = !flipped }.background(Color.White.copy(alpha = 0.06f), shape).border(1.dp, Color.White.copy(alpha = 0.15f), shape).padding(Spacing.m),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        Box(Modifier.size(64.dp).graphicsLayer { rotationY = rotation }, contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val r = size.minDimension / 2
                val path = Path().apply {
                    for (k in 0 until sides) {
                        val a = k.toDouble() / sides * 2 * Math.PI - Math.PI / 2
                        val x = center.x + (cos(a) * r).toFloat()
                        val y = center.y + (sin(a) * r).toFloat()
                        if (k == 0) moveTo(x, y) else lineTo(x, y)
                    }
                    close()
                }
                drawPath(path, tierColor)
                drawPath(path, Color.White.copy(alpha = 0.85f), style = Stroke(2.dp.toPx()))
            }
            Icon(medal.icon, null, tint = if (medal.tier == 0) Color.White.copy(alpha = 0.4f) else AppColors.ink, modifier = Modifier.size(26.dp))
        }
        Text(medal.title, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color.White, textAlign = TextAlign.Center, maxLines = 2)
        if (flipped || medal.tier < 3) {
            LinearProgressIndicator(
                { medal.progress.toFloat() }, Modifier.fillMaxWidth(),
                color = if (medal.tier == 3) AppColors.marker else AppColors.cobalt, trackColor = Color.White.copy(alpha = 0.15f),
            )
            Text(medal.detail, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = Color.White.copy(alpha = 0.7f), textAlign = TextAlign.Center, maxLines = 2)
        }
    }
}
