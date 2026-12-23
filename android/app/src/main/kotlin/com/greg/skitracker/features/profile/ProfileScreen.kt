package com.greg.skitracker.features.profile

import androidx.compose.runtime.saveable.rememberSaveable
import com.greg.skitracker.app.navigator
import com.greg.skitracker.app.Screen
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.statusBarsPadding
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
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.DownhillSkiing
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
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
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
import com.greg.skitracker.core.crew.CrewCard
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
import com.greg.skitracker.features.crew.CrewLiveSection
import com.greg.skitracker.features.history.rememberSeasonTotals
import com.greg.skitracker.features.history.rememberTechniqueTotals
import com.greg.skitracker.features.history.shortDate
import com.greg.skitracker.features.settings.SettingsScreen
import java.io.File
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Profil (wie `ProfileView.swift`): du selbst (Avatar, Summen, Bestwerte), deine Crew (Freunde, Rangliste,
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
    val me = myCard(crew, c.defaultResort?.id ?: "", totals, technique)
    val nav = navigator
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        TabHeader(
            "Profil", router.profilePage,
            listOf(
                TabOption(ProfilePage.ME, "Ich", Icons.Filled.Person),
                TabOption(ProfilePage.CREW, "Crew", Icons.Filled.Groups),
            ),
            { router.profilePage = it }, subtitle = crew.myName, doodle = router.profilePage.doodle, doodleBlob = AppColors.cobaltSoft,
        ) { RoundIconButton(Icons.Filled.Settings, "Einstellungen", { nav.push(Screen.Settings) }, size = 40.dp) }
        when (router.profilePage) {
            ProfilePage.ME -> MePage(me, totals, technique, all.filter { !it.isActive })
            ProfilePage.CREW -> CrewPage(me, totals?.collection)
        }
    }
}

/** Deine eigene Crew-Karte aus den Saisonwerten. */
private fun myCard(crew: CrewStore.State, resortID: String, totals: SeasonTotals?, technique: TechniqueTotals?): CrewCard {
    var card = CrewCard(id = crew.myID, name = crew.myName, color = crew.myColor, resortID = resortID, updated = System.currentTimeMillis() / 1000.0)
    if (totals != null) {
        card = card.copy(
            days = totals.days, runs = totals.runs, descent = totals.descent, distance = totals.distance,
            topSpeed = totals.records.entry(RecordBook.Entry.Kind.TOP_SPEED)?.value ?: 0.0,
            pistes = totals.collection?.items?.filter { it.driven }?.map { it.key } ?: emptyList(),
            pisteTotal = totals.collection?.items?.size ?: 0,
        )
    }
    return card.copy(longestAirtime = technique?.longestJump?.value, maxLean = technique?.deepestLean?.value, maxG = technique?.hardestTurn?.value)
}

/** Runder Sticker mit Anfangsbuchstabe in der Farbe des Fahrers. */
@Composable
fun AvatarSticker(initial: String, color: String, size: Dp = 44.dp) {
    val off = 2.5.dp
    Box(Modifier.size(size + off)) {
        Box(Modifier.offset(off, off).size(size).background(AppColors.hardShadow, CircleShape))
        Box(
            Modifier.size(size).background(hexColor(color), CircleShape).border(Sticker.border, AppColors.outline, CircleShape),
            contentAlignment = Alignment.Center,
        ) { Text(initial, color = Color.White, fontSize = (size.value * 0.42f).sp, fontWeight = FontWeight.ExtraBold) }
    }
}

private fun percent(v: Double) = "${(v * 100).roundToInt()} %"

// MARK: Ich

@Composable
private fun MePage(card: CrewCard, totals: SeasonTotals?, technique: TechniqueTotals?, allDays: List<com.greg.skitracker.core.store.DayRecord>) {
    val c = LocalContext.current.container
    val context = LocalContext.current
    val crew by c.crew.state.collectAsState()
    var editing by remember { mutableStateOf(false) }
    var name by remember(crew.myName) { mutableStateOf(crew.myName) }
    PageScroll {
        com.greg.skitracker.features.history.SeasonPicker(allDays)
        AppCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                AvatarSticker(card.initial, card.color, 72.dp)
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
                    if (editing) {
                        BasicTextField(
                            name, { name = it }, singleLine = true,
                            textStyle = AppText.title.copy(color = AppColors.textPrimary),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                            keyboardActions = KeyboardActions(onDone = { c.crew.setName(name.trim().ifEmpty { "Ich" }); editing = false }),
                            modifier = Modifier.fillMaxWidth().background(AppColors.field, RoundedCornerShape(Radius.s)).padding(Spacing.s),
                        )
                    } else {
                        Row(Modifier.pressable { editing = true }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                            Text(card.name, style = AppText.title, color = AppColors.textPrimary)
                            Icon(Icons.Filled.Edit, "Name ändern", tint = AppColors.textTertiary, modifier = Modifier.size(14.dp))
                        }
                    }
                    Text(if (card.days == 1) "1 Skitag diese Saison" else "${card.days} Skitage diese Saison", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                for (hex in CrewStore.PALETTE) {
                    val selected = hex == crew.myColor
                    val scale by animateFloatAsState(if (selected) 1.15f else 1f, label = "color")
                    Box(
                        Modifier.size(28.dp).scale(scale).background(hexColor(hex), CircleShape)
                            .border(if (selected) 3.dp else 1.dp, AppColors.outline, CircleShape).pressable { c.crew.setColor(hex) },
                    )
                }
            }
        }
        SectionTitle("Deine Saison")
        TileGrid(
            2,
            listOf(
                { m -> StatTile("Bergab", Format.altitude(card.descent), m, icon = Icons.Filled.SouthEast) },
                { m -> StatTile("Strecke", Format.distance(card.distance), m, icon = Icons.Filled.Straighten) },
                { m -> StatTile("Abfahrten", "${card.runs}", m, icon = Icons.Filled.DownhillSkiing, chart = MiniChart.Dots(min(card.runs, 14), 14)) },
                { m -> StatTile("Spitze", Format.speed(card.topSpeed), m, icon = Icons.Filled.Speed) },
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
        PrimaryButton("Meine Crew-Karte teilen", Modifier.fillMaxWidth(), Icons.Filled.Share) { shareCard(context, card) }
    }
}

/** Teilt deine Crew-Karte als `.skicrew`-Datei über das Android-Teilen-Menü. */
private fun shareCard(context: Context, card: CrewCard) {
    val dir = File(context.cacheDir, "share").apply { mkdirs() }
    val file = File(dir, "${card.name.replace("/", "-")}.${CrewCard.FILE_EXTENSION}")
    file.writeBytes(card.encoded())
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "application/json"
        putExtra(Intent.EXTRA_STREAM, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, "Crew-Karte teilen").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

// MARK: Crew

@Composable
private fun CrewPage(me: CrewCard, collection: PisteCollection?) {
    val c = LocalContext.current.container
    val context = LocalContext.current
    val crew by c.crew.state.collectAsState()
    val demo by c.crew.demoPosition.collectAsState()
    var metric by remember { mutableStateOf(HeadToHead.Metric.COMPLETION) }
    var opponentID by remember { mutableStateOf<String?>(null) }
    var importMessage by remember { mutableStateOf<String?>(null) }
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        importMessage = runCatching {
            val data = context.contentResolver.openInputStream(uri)!!.use { it.readBytes() }
            "${c.crew.importCard(data).name} ist jetzt in deiner Crew."
        }.getOrElse { it.message ?: "Die Datei ist keine Crew-Karte." }
    }
    DisposableEffect(Unit) {
        c.crew.startLive()
        onDispose { c.crew.stopLive() }
    }
    val resort = c.defaultResort
    val friends = buildList {
        if (crew.showDemoFriend && resort != null) add(DemoFriend.card(resort, collection, me, c.crew.demoLoopPistes, System.currentTimeMillis() / 1000.0))
        addAll(crew.friends)
    }
    val opponent = friends.firstOrNull { it.id == opponentID } ?: friends.firstOrNull()
    PageScroll {
        CrewLiveSection()
        CrewRanking.ahead(me, friends).firstOrNull()?.let { ahead ->
            AppCard(padding = Spacing.m, fill = AppColors.markerSoft) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    AvatarSticker(ahead.initial, ahead.color, 40.dp)
                    Column(Modifier.weight(1f)) {
                        Text("${ahead.name} hat dich überholt", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
                        Text("${percent(ahead.completion)} gegen deine ${percent(me.completion)} der Pisten", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.ink.copy(alpha = 0.7f))
                    }
                    Box(
                        Modifier.pressable { c.router.tab = AppTab.Mountain; c.router.mountainPage = MountainPage.PISTES }
                            .background(Color.White, CircleShape).border(1.5.dp, AppColors.outline, CircleShape).padding(horizontal = Spacing.m, vertical = 7.dp),
                    ) { Text("Aufholen", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.ink) }
                }
            }
        }
        if (opponent != null) {
            HeadToHeadCard(me, opponent)
            if (friends.size > 1) {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    for (f in friends) {
                        Row(
                            Modifier.pressable { opponentID = f.id }
                                .background(if (f.id == opponent.id) AppColors.marker else AppColors.surface, CircleShape)
                                .border(1.5.dp, AppColors.outline, CircleShape).padding(4.dp).padding(end = Spacing.s),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
                        ) {
                            AvatarSticker(f.initial, f.color, 26.dp)
                            Text(f.name, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
                        }
                    }
                }
            }
        }
        SectionTitle("Rangliste ${resort?.manifest?.name ?: ""}")
        GroupPicker(
            metric,
            listOf(HeadToHead.Metric.COMPLETION to "Pisten", HeadToHead.Metric.DESCENT to "Höhenmeter", HeadToHead.Metric.TOP_SPEED to "Tempo", HeadToHead.Metric.RUNS to "Fahrten"),
            { metric = it },
        )
        LeaderboardCard(CrewRanking.ranked(friends + me, metric), me.id, metric)
        SectionTitle("Crew-Karten")
        AppCard(padding = Spacing.m) {
            friends.forEachIndexed { i, f ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    AvatarSticker(f.initial, f.color, 36.dp)
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                            Text(f.name, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                            if (f.isDemo) Box(Modifier.scale(0.85f)) { StickerChip("Beispiel", fill = AppColors.cobaltSoft) }
                        }
                        val status = if (f.isDemo) demo?.let { if (it.onLift) "live: im Lift ${it.title}" else "live: ${it.title}" } ?: "fährt gerade in ${resort?.manifest?.name ?: "der Nähe"}"
                        else "Stand ${shortDate(f.updated)}"
                        Text(status, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
                    }
                    if (f.isDemo) RoundIconButton(Icons.Filled.Map, "Auf der Karte zeigen", { c.router.tab = AppTab.Today }, size = 36.dp)
                    else RoundIconButton(Icons.Filled.Delete, "Entfernen", { c.crew.remove(f) }, tint = AppColors.danger, size = 36.dp)
                }
                if (i < friends.lastIndex) HorizontalDivider(color = AppColors.stroke)
            }
            if (friends.isEmpty()) Text("Noch keine Crew-Karten.", fontSize = 13.sp, color = AppColors.textSecondary)
        }
        AppCard(padding = Spacing.m) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Icon(Icons.Filled.DownhillSkiing, null, tint = AppColors.textPrimary, modifier = Modifier.size(18.dp))
                Text("Beispielfreund Alex fährt mit", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
                Switch(crew.showDemoFriend, { c.crew.setShowDemoFriend(it) }, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.cobalt))
            }
        }
        SecondaryButton("Crew-Karte eines Freunds importieren", Modifier.fillMaxWidth(), Icons.Filled.Download) { importer.launch(arrayOf("*/*")) }
        importMessage?.let { Banner(it, AppColors.accentText, Icons.Filled.Info) }
        Text(
            "Für Rangliste und Kopf an Kopf: Freunde schicken dir ihre Crew-Karte (Profil → Ich → „Meine Crew-Karte teilen“), du importierst sie hier.",
            fontSize = 13.sp, color = AppColors.textSecondary,
        )
    }
}

private fun HeadToHead.Metric.title() = when (this) {
    HeadToHead.Metric.COMPLETION -> "Pisten"
    HeadToHead.Metric.DESCENT -> "Höhenmeter"
    HeadToHead.Metric.TOP_SPEED -> "Höchsttempo"
    HeadToHead.Metric.RUNS -> "Abfahrten"
    HeadToHead.Metric.AIRTIME -> "Längster Sprung"
    HeadToHead.Metric.LEAN -> "Kurvenlage"
}

private fun HeadToHead.Metric.format(v: Double) = when (this) {
    HeadToHead.Metric.COMPLETION -> percent(v)
    HeadToHead.Metric.DESCENT -> Format.altitude(v)
    HeadToHead.Metric.TOP_SPEED -> Format.speed(v)
    HeadToHead.Metric.RUNS -> "${v.toInt()}"
    HeadToHead.Metric.AIRTIME -> Format.decimal(v, 1) + " s"
    HeadToHead.Metric.LEAN -> "${v.roundToInt()}°"
}

/** Kopf an Kopf: Punktestand oben, je Wert ein Balken zur Seite des Führenden. */
@Composable
private fun HeadToHeadCard(me: CrewCard, friend: CrewCard) {
    val h2h = HeadToHead(me, friend)
    AppCard {
        Text("Kopf an Kopf", style = AppText.eyebrow, color = AppColors.textSecondary)
        Row(verticalAlignment = Alignment.CenterVertically) {
            AvatarSticker(me.initial, me.color, 40.dp)
            Text("Du", Modifier.padding(start = Spacing.s), fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            Text("${h2h.myScore} – ${h2h.theirScore}", fontSize = 34.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            Text(friend.name, Modifier.padding(end = Spacing.s), fontSize = 17.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            AvatarSticker(friend.initial, friend.color, 40.dp)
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
private fun LeaderboardCard(entries: List<CrewCard>, meID: String, metric: HeadToHead.Metric) {
    AppCard(padding = Spacing.m) {
        entries.forEachIndexed { i, card ->
            Row(
                Modifier.fillMaxWidth().background(if (card.id == meID) AppColors.cobaltSoft else Color.Transparent, RoundedCornerShape(Radius.s))
                    .padding(horizontal = Spacing.s, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
            ) {
                Box(
                    Modifier.size(32.dp).background(when (i) { 0 -> AppColors.marker; 1 -> AppColors.cobalt; else -> AppColors.field }, CircleShape)
                        .border(1.5.dp, AppColors.outline, CircleShape),
                    contentAlignment = Alignment.Center,
                ) { Text("${i + 1}", fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = if (i == 1) AppColors.onAccent else AppColors.ink) }
                AvatarSticker(card.initial, card.color, 30.dp)
                Text(if (card.id == meID) "Du" else card.name, Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text(metric.format(CrewRanking.value(card, metric)), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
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
