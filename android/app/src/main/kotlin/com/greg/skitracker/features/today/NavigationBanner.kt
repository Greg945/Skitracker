package com.greg.skitracker.features.today

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.SportsScore
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.core.routing.RouteTimetable
import com.greg.skitracker.core.routing.SkiRoute
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PisteDot
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.Sticker
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.features.mountain.RouteStepRow
import com.greg.skitracker.features.mountain.icon
import com.greg.skitracker.features.mountain.instruction

/**
 * Führung auf der Piste über der Karte (wie `NavigationBanner.swift`): nächster Schritt groß („320 m · Links auf
 * Piste 14“), Restweg und Beenden. Vibriert bei jedem neuen Schritt und kurz davor, stärker beim Neuberechnen.
 */
@Composable
fun NavigationBanner(modifier: Modifier = Modifier) {
    val c = LocalContext.current.container
    val state by c.navigation.state.collectAsState()
    val route = state.route ?: return
    val haptics = LocalHapticFeedback.current
    var showSteps by remember { mutableStateOf(false) }
    LaunchedEffect(state.cue) { if (state.cue > 0) haptics.performHapticFeedback(HapticFeedbackType.LongPress) }
    LaunchedEffect(state.reroutes) { if (state.reroutes > 0) haptics.performHapticFeedback(HapticFeedbackType.Reject) }
    val progress = state.progress
    val status by c.resortStatus.status.collectAsState()
    // Rechnet mit jedem neuen Standort neu
    val timetable = remember(route, progress, state.goalKey, status) {
        RouteTimetable.today(route, progress?.along ?: 0.0, state.goalKey, System.currentTimeMillis() / 1000.0, c.resortStatus.hours, status)
    }
    val index = progress?.stepIndex ?: 0
    val current = route.steps.getOrNull(index) ?: route.steps.firstOrNull()
    val next = route.steps.getOrNull(index + 1)
    val shape = RoundedCornerShape(Radius.l)
    Box(modifier.padding(end = 4.dp, bottom = 4.dp)) {
        Box(Modifier.matchParentSize().offset(4.dp, 4.dp).background(AppColors.hardShadow, shape))
        Column(Modifier.fillMaxWidth().clip(shape).background(AppColors.ink).border(Sticker.border, AppColors.outline, shape).animateContentSize()) {
            if (state.blocked.isNotEmpty()) Row(
                Modifier.fillMaxWidth().background(AppColors.marker).padding(horizontal = Spacing.m, vertical = Spacing.s),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
            ) {
                Icon(Icons.Filled.Warning, null, tint = AppColors.ink)
                Text("${state.blocked.joinToString(", ")} zu, kein anderer Weg gefunden", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
            }
            if (progress?.arrived == true) {
                Row(Modifier.padding(Spacing.m), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Icon(Icons.Filled.SportsScore, null, tint = AppColors.marker, modifier = Modifier.size(30.dp))
                    Column(Modifier.weight(1f)) {
                        Text(if (state.isTour) "Runde geschafft!" else "Angekommen!", style = AppText.title, color = Color.White)
                        Text(route.goalTitle, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Color.White)
                    }
                    RoundIconButton(Icons.Filled.Close, "Navigation beenden", { c.navigation.stop() }, size = 36.dp)
                }
                return@Column
            }
            if (state.blocked.isEmpty()) timetable?.riskText?.let { text ->
                Row(
                    Modifier.fillMaxWidth().background(AppColors.marker).padding(horizontal = Spacing.m, vertical = Spacing.s),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s),
                ) {
                    Icon(Icons.Filled.Schedule, null, tint = AppColors.ink)
                    Text(text, fontSize = 13.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
                }
            }
            val step = (if (progress == null) current else next ?: current) ?: return@Column
            Row(Modifier.padding(Spacing.m), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Box(
                    Modifier.size(56.dp).background(AppColors.gradient(AppColors.marker), RoundedCornerShape(16.dp)).border(2.dp, AppColors.outline, RoundedCornerShape(16.dp)),
                    contentAlignment = Alignment.Center,
                ) { Icon(step.icon, null, tint = AppColors.ink, modifier = Modifier.size(30.dp)) }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    val toNext = progress?.toNext
                    when {
                        progress == null -> Text("Los geht's", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.marker)
                        toNext != null && next != null -> BigNumber(formatted = Format.distance(toNext), style = AppText.metric, color = Color.White)
                        else -> Text("Bis zum Ziel", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = Color.White)
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                        Text(step.instruction, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                        (step.kind as? SkiRoute.Step.Kind.Piste)?.let { PisteDot(it.difficulty.color, 10.dp) }
                        Text(step.title, fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = Color.White, maxLines = 1)
                    }
                }
                RoundIconButton(Icons.Filled.Close, "Navigation beenden", { c.navigation.stop() }, size = 36.dp)
            }
            Row(
                Modifier.fillMaxWidth().height(34.dp).background(AppColors.cobalt).clickable { showSteps = !showSteps }.padding(horizontal = Spacing.m),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    if (state.isTour) "Noch ${Format.distance(progress?.remaining ?: route.distance)} · Runde: ${route.goalTitle}"
                    else "Noch ${Format.distance(progress?.remaining ?: route.distance)} bis ${route.goalTitle}", Modifier.weight(1f),
                    fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.onAccent, maxLines = 1,
                )
                timetable?.let {
                    Text("an ca. ${RouteTimetable.clock(it.arrival)}", Modifier.padding(horizontal = Spacing.s), fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.onAccent, maxLines = 1)
                }
                Icon(if (showSteps) Icons.Filled.KeyboardArrowUp else Icons.AutoMirrored.Filled.List, "Schritte", tint = AppColors.onAccent, modifier = Modifier.size(16.dp))
            }
            if (showSteps) {
                Column(Modifier.fillMaxWidth().background(Color.White).padding(horizontal = Spacing.m)) {
                    for (s in route.steps) RouteStepRow(s, highlighted = s.index == index)
                }
            }
        }
    }
}

private fun Modifier.matchParentSize(): Modifier = this
