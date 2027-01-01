package com.greg.skitracker.features.ratings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.crew.CrewRatings
import com.greg.skitracker.core.crew.DemoFriend
import com.greg.skitracker.core.crew.PisteTime
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.FoldCard
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.features.profile.RiderAvatar
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

/** Beste Zeiten aller Freunde je Piste, dazu die von Alex, solange der Beispielfreund mitfährt. */
@Composable
private fun rememberAllFriendTimes(): List<Pair<CrewRatings.Rater, Map<String, PisteTime>>> {
    val c = LocalContext.current.container
    val live by c.crewLive.state.collectAsState()
    val crew by c.crew.state.collectAsState()
    val demo = remember(crew, live.hasFriends) { c.crew.showsDemo(live.hasFriends) }
    val demoTimes by produceState(emptyMap<String, PisteTime>(), demo) {
        value = if (!demo) emptyMap() else withContext(Dispatchers.Default) { c.course?.let { DemoFriend.times(it, System.currentTimeMillis() / 1000.0) }.orEmpty() }
    }
    return remember(live.friends, live.friendRatings, demoTimes) {
        live.friends.mapNotNull { f -> live.friendRatings[f.id]?.times?.takeIf { it.isNotEmpty() }?.let { CrewRatings.Rater(f.id, f.name, f.color) to it } } +
            (if (demoTimes.isEmpty()) emptyList() else listOf(CrewRatings.Rater(DemoFriend.DEMO_ID, DemoFriend.NAME, DemoFriend.COLOR, isDemo = true) to demoTimes))
    }
}

/** Zeiten deiner Freunde auf einer Piste, die schnellste zuerst. */
@Composable
fun rememberFriendTimes(key: String): List<Pair<CrewRatings.Rater, PisteTime>> {
    val all = rememberAllFriendTimes()
    return remember(all, key) { all.mapNotNull { (rater, times) -> times[key]?.let { rater to it } }.sortedBy { (_, t) -> t.seconds / t.splits.size } }
}

object DuelText {
    fun gap(d: PisteTime.Duel): String {
        val s = abs(d.gap).roundToInt()
        return if (s == 0) "gleich schnell" else if (d.gap < 0) "du bist $s s schneller" else "$s s schneller als du"
    }

    private val PisteTime.Part.place: String
        get() = when (this) { PisteTime.Part.TOP -> "oben"; PisteTime.Part.MIDDLE -> "in der Mitte"; PisteTime.Part.BOTTOM -> "unten" }

    /** „Du verlierst unten 4 s und gewinnst oben 2 s.“; null = überall ähnlich schnell. */
    fun where(d: PisteTime.Duel): String? {
        val lost = d.worst?.let { "verlierst ${it.key.place} ${it.value.roundToInt()} s" }
        val won = d.best?.let { "gewinnst ${it.key.place} ${abs(it.value).roundToInt()} s" }
        return listOfNotNull(lost, won).takeIf { it.isNotEmpty() }?.joinToString(" und ", "Du ", ".")
    }
}

/** Im Pistenblatt: deine beste Fahrt gegen die deiner Freunde, gemessen auf dem gemeinsamen Stück. Ohne Zeiten von Freunden erscheint nichts. */
@Composable
fun FriendTimesCard(key: String) {
    val c = LocalContext.current.container
    val mine by c.pisteTimes.times.collectAsState()
    val friends = rememberFriendTimes(key)
    RefreshRatings()
    if (friends.isEmpty()) return
    val own = mine[key]
    AppCard {
        SectionTitle("Zeit gegen Freunde")
        for ((rater, time) in friends) {
            val duel = own?.duel(time)
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                RiderAvatar(rater.id, rater.initial, rater.color, 36.dp)
                Column(Modifier.weight(1f)) {
                    Text(rater.name + if (rater.isDemo) " (Beispiel)" else "", fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                    Text(
                        if (duel != null) DuelText.gap(duel) else "am ${Format.shortDay(time.t.toDouble())}",
                        fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = if (duel != null && duel.gap <= -0.5) AppColors.markerInk else AppColors.textSecondary,
                    )
                    duel?.let(DuelText::where)?.let { Text(it, fontSize = 12.sp, color = AppColors.textSecondary) }
                }
                Column(horizontalAlignment = Alignment.End) {
                    Text(Format.duration(duel?.other ?: time.seconds), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                    Text(if (duel != null) "du ${Format.duration(duel.mine)}" else "max ${time.topSpeed} km/h", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                }
            }
        }
        Text(
            if (own == null) "Den Vergleich gibt es, sobald du die Piste fast ganz gefahren bist."
            else "Jeweils die beste Fahrt, auf dem Stück, das ihr beide gefahren seid. Stehzeiten zählen mit.",
            fontSize = 12.sp, color = AppColors.textTertiary,
        )
    }
}

/** Im Freundesprofil: auf welchen Pisten wer schneller ist. Zugeklappt, denn es können viele sein. */
@Composable
fun FriendDuelsCard(friendID: String, name: String) {
    val c = LocalContext.current.container
    val nav = navigator
    val resort = c.defaultResort ?: return
    val mine by c.pisteTimes.times.collectAsState()
    val times = rememberAllFriendTimes().firstOrNull { it.first.id == friendID }?.second ?: return
    val duels = remember(mine, times) {
        times.mapNotNull { (key, t) -> mine[key]?.duel(t)?.let { key to it } }.sortedWith { a, b -> PisteCollection.naturalCompare(a.first, b.first) }
    }
    if (duels.isEmpty()) return
    val faster = duels.count { it.second.gap <= -0.5 }
    FoldCard("Zeitvergleich", "Auf $faster von ${duels.size} ${if (duels.size == 1) "Piste" else "Pisten"} bist du schneller") {
        duels.forEachIndexed { i, (key, d) ->
            if (i > 0) HorizontalDivider(color = AppColors.stroke)
            Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).pressable { nav.push(Screen.Element(key)) }, verticalAlignment = Alignment.CenterVertically) {
                Text(resort.titleForGroup(key), Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, maxLines = 1)
                val s = abs(d.gap).roundToInt()
                Text(
                    if (s == 0) "gleich schnell" else if (d.gap < 0) "du $s s schneller" else "$name $s s schneller",
                    fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = if (d.gap <= -0.5) AppColors.markerInk else AppColors.textSecondary,
                )
            }
        }
    }
}
