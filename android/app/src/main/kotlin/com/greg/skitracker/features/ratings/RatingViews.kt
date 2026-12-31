package com.greg.skitracker.features.ratings

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.AddComment
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.SevereCold
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.greg.skitracker.app.AppContainer
import com.greg.skitracker.app.container
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.crew.CrewProfile
import com.greg.skitracker.core.crew.CrewRatings
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.crew.PisteRating
import com.greg.skitracker.core.crew.PisteReport
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PisteNumber
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.sticker
import com.greg.skitracker.features.profile.RiderAvatar

// Bausteine

/** Sterne zum Ansehen, auch halb gefüllt. Mint mit Tinte-Rand, denn Gelb gibt es in der App nicht. */
@Composable
fun StarsView(value: Double, size: Dp = 16.dp) {
    val label = RatingText.stars(value)
    Row(Modifier.clearAndSetSemantics { contentDescription = label }, horizontalArrangement = Arrangement.spacedBy(size * 0.06f)) {
        for (n in 0 until 5) StarShape(value - n, size)
    }
}

/** [fill] 0…1, wie viel des Sterns gefüllt ist. */
@Composable
private fun StarShape(fill: Double, size: Dp) {
    val share = fill.coerceIn(0.0, 1.0).toFloat()
    Box(Modifier.size(size)) {
        if (share > 0) Icon(
            Icons.Filled.Star, null, tint = AppColors.marker,
            modifier = Modifier.size(size).drawWithContent { clipRect(right = this.size.width * share) { this@drawWithContent.drawContent() } },
        )
        Icon(Icons.Filled.StarBorder, null, tint = if (share > 0) AppColors.ink else AppColors.quiet, modifier = Modifier.size(size))
    }
}

/** Sterne zum Vergeben, groß genug für Handschuhe. [stars] null = noch nicht bewertet. */
@Composable
fun StarPicker(stars: Int?, size: Dp = 30.dp, onRate: (Int) -> Unit) {
    val haptics = LocalHapticFeedback.current
    Row {
        for (n in 1..5) {
            Box(
                Modifier.size(width = 44.dp, height = 48.dp)
                    .semantics { contentDescription = RatingText.stars(n.toDouble()); selected = n == stars }
                    .clickable(remember { MutableInteractionSource() }, indication = null) {
                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove); onRate(n)
                    },
                contentAlignment = Alignment.Center,
            ) { StarShape(if (n <= (stars ?: 0)) 1.0 else 0.0, size) }
        }
    }
}

object RatingText {
    fun stars(value: Double) = when {
        value == 1.0 -> "1 Stern"
        value == Math.floor(value) -> "${value.toInt()} Sterne"
        else -> "${average(value)} Sterne"
    }

    /** „4,3“ */
    fun average(value: Double) = Format.decimal(value, 1)
    fun count(n: Int) = if (n == 1) "1 Bewertung" else "$n Bewertungen"
    fun tags(tags: List<PisteRating.Tag>) = tags.joinToString(" · ") { it.title }
    fun day(t: Double): String = Format.shortDay(t).let { if (it == Format.shortDay(System.currentTimeMillis() / 1000.0)) "heute" else it }
}

private val PisteReport.Condition.icon: ImageVector
    get() = when (this) {
        PisteReport.Condition.GROOMED -> Icons.Filled.Verified
        PisteReport.Condition.POWDER -> Icons.Filled.AcUnit
        PisteReport.Condition.ICY -> Icons.Filled.SevereCold
        PisteReport.Condition.SLUSHY -> Icons.Filled.WaterDrop
        PisteReport.Condition.MOGULS -> Icons.Filled.Landscape
        PisteReport.Condition.STONES -> Icons.Filled.Warning
        PisteReport.Condition.CROWDED -> Icons.Filled.Groups
    }

private val PisteReport.Condition.tint: Color
    get() = when (this) {
        PisteReport.Condition.GROOMED, PisteReport.Condition.POWDER -> AppColors.success
        PisteReport.Condition.ICY, PisteReport.Condition.STONES -> AppColors.danger
        else -> AppColors.warning
    }

/** Deine Bewertungen und die deiner Freunde, dazu die von Alex, solange der Beispielfreund mitfährt. */
@Composable
fun rememberCrewRatings(): CrewRatings {
    val c = LocalContext.current.container
    val own by c.ratings.state.collectAsState()
    val crew by c.crew.state.collectAsState()
    val live by c.crewLive.state.collectAsState()
    val demo = c.crew.showsDemo(live.hasFriends)
    val friends = live.friends.map { CrewRatings.Rater(it.id, it.name, it.color) }
    return remember(own.book, crew.myName, crew.myColor, friends, live.friendRatings, demo) {
        CrewRatings(buildList {
            add(CrewRatings.Rater(CrewRatings.ME, crew.myName, crew.myColor) to own.book)
            for (f in friends) live.friendRatings[f.id]?.let { add(f to it) }
            if (demo) add(CrewRatings.Rater(DemoFriend.DEMO_ID, DemoFriend.NAME, DemoFriend.COLOR, isDemo = true) to DemoFriend.ratings(System.currentTimeMillis() / 1000.0))
        })
    }
}

/** Eine Ansicht zeigt Bewertungen: die der Freunde nachsehen (höchstens jede Minute). */
@Composable
fun RefreshRatings() {
    val c = LocalContext.current.container
    LaunchedEffect(Unit) { c.crewLive.refreshRatings() }
}

// Im Pistenblatt

/** Bewertungen einer Piste (der Schnitt steht im Kopf des Blatts): deine Sterne, was deine Freunde sagen, und wie sie heute ist. */
@Composable
fun PisteRatingSection(piste: Piste) {
    val c = LocalContext.current.container
    val key = piste.groupKey
    val all = rememberCrewRatings()
    val live by c.crewLive.state.collectAsState()
    var editing by remember { mutableStateOf(false) }
    val rating = all.of(CrewRatings.ME).entries(key).firstOrNull()?.rating
    val friends = all.entries(key).filter { !it.rater.isMe }
    RefreshRatings()
    AppCard {
        Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(if (rating == null) "Wie findest du sie?" else "Deine Bewertung", Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            if (rating != null) Text(
                "Bearbeiten", Modifier.clickable { editing = true }.padding(vertical = Spacing.m),
                fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText,
            )
        }
        StarPicker(rating?.stars) { c.ratings.rate(key, it) }
        rating?.let { RatingDetails(it) }
        for (f in friends) {
            HorizontalDivider(color = AppColors.stroke)
            FriendRatingRow(f)
        }
        val note = when {
            !live.hasFriends -> if (friends.isEmpty()) "Füge Freunde hinzu, dann siehst du hier auch, was sie sagen."
            else "Alex ist nur ein Beispiel. Füge Freunde hinzu, dann siehst du hier, was sie sagen."
            friends.isEmpty() -> "Von deinen Freunden hat hier noch niemand bewertet."
            else -> null
        }
        note?.let { Text(it, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary) }
    }
    AppCard {
        Text("Zustand heute", style = AppText.eyebrow, color = AppColors.textSecondary)
        Condition(key, all.reports(key, System.currentTimeMillis() / 1000.0))
    }
    if (editing) RatingEditor(key, piste.title) { editing = false }
}

@Composable
private fun Condition(key: String, reports: List<CrewRatings.Report>) {
    val c = LocalContext.current.container
    var menu by remember { mutableStateOf(false) }
    for (r in reports) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        Box(Modifier.size(36.dp).background(r.report.condition.tint.copy(alpha = 0.15f), CircleShape), contentAlignment = Alignment.Center) {
            Icon(r.report.condition.icon, null, tint = r.report.condition.tint, modifier = Modifier.size(20.dp))
        }
        Column {
            Text(r.report.condition.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text("${if (r.rater.isMe) "Du" else r.rater.name} um ${Format.time(r.report.t)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
    }
    val own = reports.any { it.rater.isMe }
    Box {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable { menu = true },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
        ) {
            Icon(Icons.Filled.AddComment, null, tint = AppColors.accentText, modifier = Modifier.size(18.dp))
            Text(if (own) "Meldung ändern" else "Zustand melden", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText)
        }
        DropdownMenu(menu, { menu = false }) {
            for (condition in PisteReport.Condition.entries) DropdownMenuItem(
                text = { Text(condition.title) }, leadingIcon = { Icon(condition.icon, null, tint = condition.tint) },
                onClick = { menu = false; c.ratings.report(key, condition) },
            )
            if (own) {
                HorizontalDivider(color = AppColors.stroke)
                DropdownMenuItem(text = { Text("Zurücknehmen", color = AppColors.danger) }, onClick = { menu = false; c.ratings.report(key, null) })
            }
        }
    }
}

/** Eigenschaften und Kommentar unter den Sternen. */
@Composable
private fun RatingDetails(rating: PisteRating) {
    if (rating.tags.isNotEmpty()) Text(RatingText.tags(rating.tags), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
    rating.note?.let { Text("„$it“", fontSize = 15.sp, color = AppColors.textPrimary) }
}

@Composable
private fun FriendRatingRow(entry: CrewRatings.Entry) {
    Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
        RiderAvatar(entry.rater.id, entry.rater.initial, entry.rater.color, 32.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Text(entry.rater.name, Modifier.weight(1f, fill = false), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                if (entry.rater.isDemo) StickerChip("Beispiel", fill = AppColors.cobaltSoft)
                Spacer(Modifier.weight(1f))
                Text(RatingText.day(entry.rating.t), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
            StarsView(entry.rating.stars.toDouble(), 16.dp)
            RatingDetails(entry.rating)
        }
    }
}

// Bearbeiten

/** Sterne, Eigenschaften und Kommentar in Ruhe. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RatingEditor(key: String, title: String, onDismiss: () -> Unit) {
    val c = LocalContext.current.container
    val old = remember(key) { c.ratings.book.ratings[key] }
    var stars by remember { mutableStateOf(old?.stars) }
    var tags by remember { mutableStateOf(old?.tags.orEmpty().toSet()) }
    var note by remember { mutableStateOf(old?.note.orEmpty()) }
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Column(
            Modifier.fillMaxSize().background(AppColors.page).systemBarsPadding().imePadding().verticalScroll(rememberScrollState()).padding(Spacing.l),
            verticalArrangement = Arrangement.spacedBy(Spacing.l),
        ) {
            Text(title, style = AppText.title, color = AppColors.textPrimary)
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { StarPicker(stars, 36.dp) { stars = it } }
            Text("Wie ist sie?", style = AppText.eyebrow, color = AppColors.textPrimary)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
                for (tag in PisteRating.Tag.entries) {
                    val on = tag in tags
                    Box(
                        Modifier.semantics { selected = on }.pressable { tags = if (on) tags - tag else tags + tag }
                            .padding(end = 2.dp, bottom = 2.dp).heightIn(min = 44.dp)
                            .sticker(CircleShape, if (on) AppColors.cobalt else AppColors.surface, offset = 2.dp).padding(horizontal = Spacing.l, vertical = Spacing.m),
                        contentAlignment = Alignment.Center,
                    ) { Text(tag.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, color = if (on) AppColors.onAccent else AppColors.textPrimary) }
                }
            }
            Text("Kommentar", style = AppText.eyebrow, color = AppColors.textPrimary)
            BasicTextField(
                note, { note = CrewProfile.limit(it, PisteRating.MAX_NOTE, PisteRating.MAX_NOTE_BYTES) }, maxLines = 4,
                textStyle = AppText.headline.copy(color = AppColors.textPrimary, fontWeight = FontWeight.Normal),
                modifier = Modifier.fillMaxWidth(),
                decorationBox = { field ->
                    Box(Modifier.fillMaxWidth().background(AppColors.gradient(AppColors.field), RoundedCornerShape(Radius.m)).border(1.5.dp, AppColors.stroke, RoundedCornerShape(Radius.m)).padding(Spacing.m)) {
                        if (note.isEmpty()) Text("Zum Beispiel: früh am Morgen am besten", color = AppColors.textTertiary)
                        field()
                    }
                },
            )
            Text("Höchstens ${PisteRating.MAX_NOTE} Zeichen", fontSize = 12.sp, color = AppColors.textSecondary)
            PrimaryButton("Sichern", Modifier.fillMaxWidth(), enabled = stars != null) {
                stars?.let { c.ratings.rate(key, it, tags, note) }
                onDismiss()
            }
            SecondaryButton("Abbrechen", Modifier.fillMaxWidth()) { onDismiss() }
            if (old != null) SecondaryButton("Bewertung löschen", Modifier.fillMaxWidth(), tint = AppColors.danger) { c.ratings.removeRating(key); onDismiss() }
        }
    }
}

// Nach dem Skitag

private const val RATE_LIMIT = 4

/** Eine Zeile Sterne unter der letzten Abfahrt; ist die erste Piste bewertet, kommt die zweite. */
@Composable
fun RateRunRow(keys: List<String>) {
    val c = LocalContext.current.container
    val own by c.ratings.state.collectAsState()
    val key = keys.firstOrNull { it !in own.book.ratings } ?: keys.lastOrNull() ?: return
    val piste = c.defaultResort?.pisteForGroup(key) ?: return
    Row(Modifier.fillMaxWidth().semantics { contentDescription = "Wie war ${piste.title}?" }, verticalAlignment = Alignment.CenterVertically) {
        PisteNumber(piste.ref ?: "?", piste.difficulty)
        Spacer(Modifier.weight(1f))
        StarPicker(own.book.ratings[key]?.stars, 26.dp) { c.ratings.rate(key, it) }
    }
}

/**
 * Die gefahrenen Pisten eines Tages, die noch keine Bewertung haben, zum schnellen Durchtippen. [keys] ist beim Öffnen
 * festgelegt, sonst verschwindet eine Zeile unter dem Finger.
 */
@Composable
fun RatePistesCard(keys: List<String>) {
    val c = LocalContext.current.container
    val own by c.ratings.state.collectAsState()
    val live by c.crewLive.state.collectAsState()
    var showsAll by rememberSaveable { mutableStateOf(false) }
    AppCard {
        Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            Text(if (keys.size == 1) "Wie war die Piste?" else "Wie waren die Pisten?", style = AppText.headline, color = AppColors.textPrimary)
            for (key in if (showsAll) keys else keys.take(RATE_LIMIT)) {
                val piste = c.defaultResort?.pisteForGroup(key) ?: continue
                Row(Modifier.fillMaxWidth().semantics { contentDescription = piste.title }, verticalAlignment = Alignment.CenterVertically) {
                    PisteNumber(piste.ref ?: "?", piste.difficulty)
                    Spacer(Modifier.weight(1f))
                    StarPicker(own.book.ratings[key]?.stars, 28.dp) { c.ratings.rate(key, it) }
                }
            }
            if (keys.size > RATE_LIMIT && !showsAll) Text(
                "Alle ${keys.size} zeigen", Modifier.clickable { showsAll = true }.padding(vertical = Spacing.m),
                fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.accentText,
            )
            if (live.hasFriends && own.isShared) Text("Deine Freunde sehen deine Sterne.", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
    }
}

/** Pisten mit Nummer, die an diesem Tag dabei waren und noch keine Sterne haben, die meistgefahrenen zuerst. */
fun unratedPistes(segments: List<Segment>, c: AppContainer): List<String> {
    val resort = c.defaultResort ?: return emptyList()
    val numbered = PisteCollection.numberedPistes(resort)
    val rated = c.ratings.book.ratings
    return DaySummary(segments).pisteCounts.entries.filter { it.key in numbered && it.key !in rated }
        .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenComparing { a, b -> PisteCollection.naturalCompare(a.key, b.key) })
        .map { it.key }
}
