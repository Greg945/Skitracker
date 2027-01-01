package com.greg.skitracker.features.profile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.AppRouter
import com.greg.skitracker.app.AppTab
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.crew.CrewRider
import com.greg.skitracker.core.crew.CrewStats
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.routing.NavigationService
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.TileGrid
import kotlin.math.roundToInt

/** Du, wie dich deine Freunde sehen (mit der laufenden Aufzeichnung). */
@Composable
fun rememberCrewMe(): CrewRider {
    val c = LocalContext.current.container
    val crew by c.crew.state.collectAsState()
    c.tracking.live.collectAsState().value   // neu rechnen, wenn sich die Aufzeichnung ändert
    return CrewRider(CrewRider.ME, crew.myName, crew.myColor, c.crewLocation.ownStats())
}

/** Alle Freunde, auch der Beispielfreund. */
@Composable
fun rememberCrewRiders(): List<CrewRider> {
    val c = LocalContext.current.container
    val crew by c.crew.state.collectAsState()
    val live by c.crewLive.state.collectAsState()
    val me = rememberCrewMe()
    return live.friends.map { CrewRider(it.id, it.name, it.color, it.stats) } +
        (if (c.crew.showsDemo(live.hasFriends)) listOf(DemoFriend.rider(me.stats, crew.stats?.pisteTotal ?: 0, live.clock.takeIf { it > 0 } ?: (System.currentTimeMillis() / 1000.0))) else emptyList())
}

@Composable
fun demoStatus(): String {
    val p by LocalContext.current.container.crew.demoPosition.collectAsState()
    val pos = p ?: return "fährt gerade in Ischgl"
    return if (pos.onLift) "live: im Lift ${pos.title}" else "live: ${pos.title}"
}

/** Profil eines Freunds: wo er ist, sein Tag, sein Winter und der Vergleich mit dir (wie `FriendProfileView.swift`). */
@Composable
fun FriendProfileScreen(friendID: String) {
    val c = LocalContext.current.container
    val nav = navigator
    val live by c.crewLive.state.collectAsState()
    val demo by c.crew.demoPosition.collectAsState()
    DisposableEffect(Unit) {
        c.crew.startLive()
        onDispose { c.crew.stopLive() }
    }
    val rider = rememberCrewRiders().firstOrNull { it.id == friendID }
    val me = rememberCrewMe()
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        ScreenHeader(rider?.name ?: "Profil", onBack = { nav.pop() })
        if (rider == null) {
            PageScroll { Text("Ihr seid nicht mehr befreundet.", style = AppText.title, color = AppColors.textSecondary) }
            return@Column
        }
        val member = live.friends.firstOrNull { it.id == friendID }
        val point = if (rider.isDemo) demo?.point else member?.shownPosition(live.clock)?.point
        PageScroll {
            AppCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    RiderAvatar(rider.id, rider.initial, rider.color, 72.dp)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
                        Text(rider.name, style = AppText.title, color = AppColors.textPrimary, maxLines = 2)
                        Text(if (rider.isDemo) demoStatus() else member?.statusText(live.clock) ?: "", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                        if (rider.isDemo) StickerChip("Beispiel", fill = AppColors.cobaltSoft)
                    }
                }
                if (point != null) Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                    SecondaryButton("Zur Karte", Modifier.weight(1f), Icons.Filled.Map) {
                        c.router.mapMode = AppRouter.MapMode.MAP; c.router.tab = AppTab.Today; nav.popTo { false }
                    }
                    SecondaryButton("Hinführen", Modifier.weight(1f), Icons.Filled.Navigation) {
                        c.router.guide(NavigationService.Goal.Point(point, rider.name)); nav.popTo { false }
                    }
                }
            }
            com.greg.skitracker.features.ratings.FriendDuelsCard(friendID, rider.name)
            com.greg.skitracker.features.ratings.FavouritePistesSection(friendID)
            val stats = rider.stats
            if (stats == null) {
                AppCard {
                    Text("Noch keine Werte", style = AppText.title, color = AppColors.textPrimary)
                    Text("${rider.name} braucht die neueste Version der App und muss sie einmal öffnen. Oder „Meine Werte“ ist dort ausgeschaltet.",
                        fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                }
                member?.let { com.greg.skitracker.features.crew.RemoveFriendButton(it) { nav.pop() } }
                return@PageScroll
            }
            stats.today(live.clock.takeIf { it > 0 } ?: (System.currentTimeMillis() / 1000.0))?.let { t ->
                SectionTitle("Heute")
                TileGrid(3, listOf(
                    { m -> StatTile("Abfahrten", "${t.runs}", m, fill = AppColors.violetSoft) },
                    { m -> StatTile("Bergab", Format.altitude(t.descent), m, fill = AppColors.violetSoft) },
                    { m -> StatTile("Spitze", Format.speed(t.topSpeed), m) },
                ))
            }
            Text("Winter ${stats.season.name}", style = AppText.title, color = AppColors.textPrimary)
            TileGrid(2, buildList {
                add { m -> StatTile("Skitage", "${stats.days}", m) }
                add { m -> StatTile("Abfahrten", "${stats.runs}", m, fill = AppColors.violetSoft) }
                add { m -> StatTile("Bergab", Format.altitude(stats.descent), m, fill = AppColors.violetSoft) }
                add { m -> StatTile("Strecke", Format.distance(stats.distance), m) }
                add { m -> StatTile("Spitze", Format.speed(stats.topSpeed), m) }
                add { m -> StatTile("Pisten", "${stats.pistes} von ${stats.pisteTotal}", m) }
                stats.longestAirtime?.let { a -> add { m -> StatTile("Längster Sprung", Format.decimal(a, 1) + " s", m) } }
                stats.maxLean?.let { l -> add { m -> StatTile("Kurvenlage", "${l.roundToInt()}°", m) } }
            })
            val mine = me.stats
            if (mine != null && mine.winter == stats.winter) HeadToHeadCard(me, mine, rider, stats)
            member?.let { com.greg.skitracker.features.crew.RemoveFriendButton(it) { nav.pop() } }
        }
    }
}
