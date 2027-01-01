package com.greg.skitracker.features.history

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ContentCut
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.DayHighlights
import com.greg.skitracker.core.analysis.DayInput
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.analysis.RecordBook
import com.greg.skitracker.core.tracking.DayEdits
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.rememberPageScroll
import com.greg.skitracker.features.ratings.RatePistesCard
import com.greg.skitracker.features.ratings.unratedPistes
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private class Recap(val highlights: DayHighlights, val suggestedEnd: Double?, val pisteTitles: List<String>)

/**
 * Rückblick direkt nach „Skitag beenden“ (wie iOS 4.0): Höhenmeter, drei Werte, neue Bestwerte und zum ersten Mal
 * gefahrene Pisten. Fuhr man am Ende noch schnell aus dem Skigebiet hinaus, schlägt er vor, die Heimfahrt abzuschneiden.
 */
@Composable
fun DayRecapScreen(dayID: String) {
    val c = LocalContext.current.container
    val nav = navigator
    val days by c.store.days.collectAsState()
    val day = days.firstOrNull { it.id == dayID }
    val recap by produceState<Recap?>(null, day?.id, day?.segmentsVersion, day?.edits) {
        val d = day ?: return@produceState
        value = withContext(Dispatchers.Default) {
            val resort = c.resort(d.resortID) ?: c.defaultResort
            val before = days.filter { !it.isActive && it.mode == TrackingMode.SKI && it.startDate < d.startDate }
                .map { DayInput(it.id, it.startDate, c.store.segments(it), it.maxAltitude, it.descent) }
            val segments = c.store.segments(d)
            val input = DayInput(d.id, d.startDate, segments, d.maxAltitude, d.descent)
            val counted = resort?.let { r -> PisteCollection(r, RecordBook(before + input)).items.map { it.key }.toSet() } ?: emptySet()
            val highlights = DayHighlights.compute(input, before, counted)
            val suggested = if (d.edits?.trimEnd != null || resort == null) null
            else DayEdits.suggestedEnd(c.store.trimmedPoints(d), segments) { resort.manifest.contains(it) }
            Recap(highlights, suggested, highlights.newPistes.map { resort?.titleForGroup(it) ?: it })
        }
    }
    // Beim Öffnen festgelegt, sonst verschwindet eine Zeile unter dem Finger
    val toRate by produceState(emptyList<String>(), day?.id) {
        val d = day ?: return@produceState
        if (d.mode == TrackingMode.SKI) value = withContext(Dispatchers.Default) { unratedPistes(c.store.segments(d), c) }
    }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        ScreenHeader("Rückblick", onBack = { nav.pop() })
        if (day == null) return@Column
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberPageScroll()).padding(horizontal = Spacing.l).padding(bottom = Spacing.xxl).navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(Spacing.m),
        ) {
            Text("Skitag geschafft", style = AppText.title, color = AppColors.textPrimary)
            Text(Format.day(day.startDate), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            AppCard {
                Text("Höhenmeter bergab", style = AppText.eyebrow, color = AppColors.textSecondary)
                BigNumber(Format.altitude(day.descent).removeSuffix(" m"), "m")
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                StatTile("Abfahrten", "${day.runCount}", Modifier.weight(1f), fill = AppColors.violetSoft)
                StatTile("Strecke", Format.distance(day.distance), Modifier.weight(1f))
                StatTile("Spitze", Format.speed(day.maxSpeed), Modifier.weight(1f))
            }
            DayPhotoStrip(dayID)
            val r = recap
            if (r == null) {
                Box(Modifier.fillMaxWidth().height(80.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.cobalt) }
            } else {
                r.suggestedEnd?.let { end ->
                    Banner("Ab ${Format.time(end)} warst du wohl schon im Auto oder Bus. Heimfahrt abschneiden?", AppColors.accentText, Icons.Filled.ContentCut) {
                        nav.push(Screen.DayEdit(dayID))
                    }
                }
                if (r.highlights.isFirstDay) Banner("Dein erster Skitag in der App. Ab morgen gibt es hier neue Bestwerte.", AppColors.cobalt, Icons.Filled.Flag)
                if (r.highlights.records.isNotEmpty()) AppCard {
                    Text("Neue Bestwerte", style = AppText.eyebrow, color = AppColors.textSecondary)
                    for (e in r.highlights.records) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                            androidx.compose.material3.Icon(Icons.Filled.EmojiEvents, null, tint = AppColors.accentText)
                            Text(e.title(), Modifier.weight(1f), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                            Text(e.valueText(), fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                        }
                    }
                }
                if (r.pisteTitles.isNotEmpty()) AppCard {
                    Text(if (r.pisteTitles.size == 1) "Neue Piste" else "${r.pisteTitles.size} neue Pisten", style = AppText.eyebrow, color = AppColors.textSecondary)
                    Text(r.pisteTitles.joinToString(" · "), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                }
            }
            if (toRate.isNotEmpty()) RatePistesCard(toRate)
            PrimaryButton("Teilen", Modifier.fillMaxWidth(), Icons.Filled.Share) { nav.push(Screen.ShareDay(dayID)) }
            SecondaryButton("Zum Tag", Modifier.fillMaxWidth()) { nav.pop(); nav.push(Screen.DayDetail(dayID)) }
        }
    }
}
