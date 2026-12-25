package com.greg.skitracker.features.mountain

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.PisteProfile
import com.greg.skitracker.core.analysis.PisteRanking
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.features.element.color
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val PisteRanking.Order.title: String
    get() = when (this) {
        PisteRanking.Order.STEEPEST -> "Steilste"
        PisteRanking.Order.LONGEST -> "Längste"
        PisteRanking.Order.DROP -> "Höhe"
        PisteRanking.Order.NO_FLAT -> "Ohne Flach"
    }

/** Pisten vergleichen: die steilsten, längsten, höchsten und die ohne Flachstück (wie `PisteCompareView.swift`). */
@Composable
fun PisteCompareScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val resort = c.defaultResort ?: return
    var order by rememberSaveable { mutableStateOf(PisteRanking.Order.STEEPEST) }
    var level by rememberSaveable { mutableStateOf<PisteCollection.Level?>(null) }
    val ranking by produceState<PisteRanking?>(null, resort.id) {
        value = withContext(Dispatchers.Default) { PisteRanking(resort, c.terrain(resort.id)) }
    }
    val status by c.resortStatus.status.collectAsState()
    LaunchedEffect(Unit) { c.resortStatus.refresh() }
    val closed = status?.takeIf { it.isFresh(System.currentTimeMillis() / 1000.0) }?.closedGroups ?: emptySet()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Pisten vergleichen", onBack = { nav.pop() })
        val r = ranking
        if (r == null) {
            Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            return@Column
        }
        val entries = r.sorted(order, level)
        LazyColumn(
            Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(Spacing.s),
            contentPadding = PaddingValues(start = Spacing.l, end = Spacing.l, top = Spacing.s, bottom = Spacing.xxl),
        ) {
            item(key = "filter") {
                Column(verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    GroupPicker(order, PisteRanking.Order.entries.map { it to it.title }, { order = it })
                    val present = r.entries.mapNotNull { PisteCollection.Level.of(it.difficulty) }.toSet()
                    GroupPicker(level, listOf<Pair<PisteCollection.Level?, String>>(null to "Alle") + PisteCollection.Level.entries.filter { it in present }.map { it to it.title }, { level = it })
                    Text(
                        when (order) {
                            PisteRanking.Order.STEEPEST -> "Steilstes Stück auf 100 m Länge."
                            PisteRanking.Order.LONGEST -> "Längste durchgehende Abfahrt der Piste."
                            PisteRanking.Order.DROP -> "Höhenunterschied der längsten Abfahrt."
                            PisteRanking.Order.NO_FLAT -> if (entries.isEmpty()) "In dieser Farbe hat jede Piste ein Flachstück."
                            else "Kein Stück unter 6 % Gefälle, das länger als 120 m ist. Gut fürs Snowboard."
                        },
                        fontSize = 13.sp, color = AppColors.textSecondary,
                    )
                }
            }
            itemsIndexed(entries, key = { _, e -> e.key }) { index, e -> CompareRow(e, order, index + 1, e.key in closed) { nav.push(Screen.Element(e.key)) } }
        }
    }
}

@Composable
private fun CompareRow(e: PisteRanking.Entry, order: PisteRanking.Order, place: Int, isClosed: Boolean, onClick: () -> Unit) {
    val value = when (order) {
        PisteRanking.Order.STEEPEST -> "${e.steepest.roundToInt()} %"
        PisteRanking.Order.LONGEST, PisteRanking.Order.NO_FLAT -> Format.distance(e.profile.length)
        PisteRanking.Order.DROP -> Format.altitude(e.drop)
    }
    val average = "Ø ${e.profile.gradient.roundToInt()} %"
    val detail = when (order) {
        PisteRanking.Order.STEEPEST -> "$average · ${Format.distance(e.profile.length)}"
        PisteRanking.Order.LONGEST, PisteRanking.Order.DROP -> if (e.flatLength > 0) "$average · ${Format.distance(e.flatLength)} flach" else "$average · nirgends flach"
        PisteRanking.Order.NO_FLAT -> "$average · ${Format.altitude(e.drop)} Höhenunterschied"
    }
    AppCard(padding = Spacing.m, radius = Radius.m, onClick = onClick) {
        Row(
            Modifier.clearAndSetSemantics { contentDescription = "Platz $place, ${e.title}, $value, $detail" + if (isClosed) ", heute zu" else "" },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            val shape = RoundedCornerShape(Radius.s)
            Box(
                Modifier.size(48.dp, 40.dp).background(e.difficulty.color, shape).border(1.5.dp, AppColors.outline, shape), contentAlignment = Alignment.Center,
            ) { Text(e.ref, fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.onFill(e.difficulty.color), maxLines = 1) }
            Column(Modifier.weight(1f)) {
                Text(value, fontSize = 17.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                Text(detail, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
            }
            if (isClosed) Text("zu", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.danger)
            ProfileSparkline(e.profile, Modifier.size(72.dp, 30.dp))
        }
    }
}

/** Kleines Profil in einer Zeile, nach Steilheit gefärbt. Jedes füllt die Fläche aus: Es zeigt die Form, zum Vergleichen sind die Zahlen da. */
@Composable
private fun ProfileSparkline(profile: PisteProfile, modifier: Modifier) {
    Canvas(modifier) {
        val s = profile.samples
        if (s.size < 2 || profile.length <= 0) return@Canvas
        val lo = s.minOf { it.altitude }
        val span = maxOf(s.maxOf { it.altitude } - lo, 1.0)
        val pad = 2.dp.toPx()
        fun point(p: PisteProfile.Sample) = Offset(
            pad + (p.distance / profile.length).toFloat() * (size.width - 2 * pad),
            pad + (1 - (p.altitude - lo) / span).toFloat() * (size.height - 2 * pad),
        )
        for ((a, b) in s.zipWithNext()) drawLine(PisteProfile.Steepness.of(a.gradient).color, point(a), point(b), 2.5.dp.toPx(), cap = StrokeCap.Round)
    }
}
