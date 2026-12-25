package com.greg.skitracker.features.ratings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.ProfilePage
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.crew.CrewRatings
import com.greg.skitracker.core.domain.Piste
import com.greg.skitracker.core.status.ResortStatus
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.DoodleEmptyState
import com.greg.skitracker.designsystem.DoodleKind
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PisteNumber
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.features.history.rememberSeasonTotals
import com.greg.skitracker.features.mountain.withToday

private enum class RatingsPage { BEST, TIPS, MINE }

/** Berg → Pisten & Lifte → Bewertungen: die Bestenliste, Tipps der Crew und deine eigenen (wie `CrewRatingsView.swift`). */
@Composable
fun CrewRatingsScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val resort = c.defaultResort ?: return
    val live by c.crewLive.state.collectAsState()
    var page by rememberSaveable { mutableStateOf(RatingsPage.BEST) }
    val all = rememberCrewRatings()
    val collection = withToday(rememberSeasonTotals())?.collection
    // Pisten mit Nummer, die dir noch fehlen
    val undriven = remember(collection) { collection?.items.orEmpty().filter { !it.driven }.map { it.key }.toSet() }
    val rows = remember(all, page, undriven) {
        when (page) {
            RatingsPage.BEST -> all.ranking()
            RatingsPage.TIPS -> all.tips(undriven)
            RatingsPage.MINE -> all.of(CrewRatings.ME).ranking()
        }.mapNotNull { row -> resort.pisteForGroup(row.key)?.let { it to row } }
    }
    RefreshRatings()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Bewertungen", onBack = { nav.pop() })
        LazyColumn(
            Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(Spacing.s),
            contentPadding = PaddingValues(start = Spacing.l, end = Spacing.l, top = Spacing.s, bottom = Spacing.xxl),
        ) {
            item(key = "page") {
                GroupPicker(page, listOf(RatingsPage.BEST to "Beste", RatingsPage.TIPS to "Tipps für dich", RatingsPage.MINE to "Von dir"), { page = it })
            }
            if (rows.isEmpty()) {
                // Solange die eigenen Fahrten noch geladen werden, gibt es noch keine Tipps zu melden
                if (page != RatingsPage.TIPS || collection != null) item(key = "empty") { Empty(page, live.isMember) }
            } else {
                item(key = "note") {
                    val note = when (page) {
                        RatingsPage.BEST -> if (live.isMember) "Schnitt aus deinen Sternen und denen deiner Crew." else "In einer Crew zählen hier auch die Sterne deiner Freunde."
                        RatingsPage.TIPS -> "Deine Freunde geben ihnen mindestens 4 Sterne, und du bist sie noch nicht gefahren."
                        RatingsPage.MINE -> "Antippen, um etwas zu ändern."
                    } + if (page != RatingsPage.MINE && all.books.any { it.first.isDemo }) " Alex ist nur ein Beispiel." else ""
                    Text(note, fontSize = 13.sp, color = AppColors.textSecondary)
                }
                items(rows, key = { it.second.key }) { (piste, row) -> RatedPisteRow(piste, row, showsCount = page != RatingsPage.MINE) }
            }
        }
    }
}

@Composable
private fun Empty(page: RatingsPage, isMember: Boolean) {
    val c = LocalContext.current.container
    val nav = navigator
    when {
        page != RatingsPage.TIPS -> DoodleEmptyState(DoodleKind.STAR, "Noch keine Bewertungen", "Tippe eine Piste auf der Karte an und vergib Sterne.", blob = AppColors.violetSoft)
        isMember -> DoodleEmptyState(DoodleKind.PEAK_FLAG, "Gerade keine Tipps", "Hier stehen Pisten, die deine Freunde mögen und die dir noch fehlen.", blob = AppColors.violetSoft)
        else -> DoodleEmptyState(
            DoodleKind.PEAK_FLAG, "Tipps kommen von Freunden",
            "In einer Crew siehst du hier Pisten, die deine Freunde mögen und die dir noch fehlen.", blob = AppColors.violetSoft,
        ) {
            SecondaryButton("Zur Crew") { c.router.profilePage = ProfilePage.CREW; c.router.tab = AppTab.Profile; nav.popTo { false } }
        }
    }
}

/** Piste mit Sternen, Zahl der Stimmen und häufigsten Eigenschaften. [showsCount]: Bei einer einzelnen Person ist die Zahl der Stimmen immer 1. */
@Composable
fun RatedPisteRow(piste: Piste, summary: CrewRatings.Summary, showsCount: Boolean = true) {
    val c = LocalContext.current.container
    val nav = navigator
    val status by c.resortStatus.status.collectAsState()
    val isClosed = status?.takeIf { it.isFresh(System.currentTimeMillis() / 1000.0) }?.state(summary.key) == ResortStatus.State.CLOSED
    val detail = ((if (showsCount) listOf(RatingText.count(summary.count)) else emptyList()) + summary.tags.map { it.title }).joinToString(" · ")
    AppCard(padding = Spacing.m, radius = Radius.m, onClick = { nav.push(Screen.Element(summary.key)) }) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            PisteNumber(piste.ref ?: "–", piste.difficulty)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    StarsView(summary.average, 18.dp)
                    Text(RatingText.average(summary.average), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                }
                if (detail.isNotEmpty()) Text(detail, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 2)
            }
            if (isClosed) Text("zu", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.danger)
            Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
        }
    }
}

private const val FAVOURITES = 5

/** Lieblingspisten im Profil eines Freunds. */
@Composable
fun FavouritePistesSection(friendID: String) {
    val resort = LocalContext.current.container.defaultResort ?: return
    val rows = rememberCrewRatings().of(friendID).ranking().filter { it.average >= CrewRatings.TIP_AVERAGE }.take(FAVOURITES)
    RefreshRatings()
    if (rows.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.s)) {
        SectionTitle("Lieblingspisten")
        for (row in rows) resort.pisteForGroup(row.key)?.let { RatedPisteRow(it, row, showsCount = false) }
    }
}
