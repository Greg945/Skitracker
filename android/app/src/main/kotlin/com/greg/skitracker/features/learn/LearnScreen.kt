package com.greg.skitracker.features.learn

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.learn.Chapter
import com.greg.skitracker.core.learn.Drill
import com.greg.skitracker.core.learn.SnowboardCourse
import com.greg.skitracker.core.learn.Stage
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.FoldCard
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PercentRing
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable

/** Berg → Übersicht → „Snowboard lernen“: Snowboard für Leute, die noch nie gefahren sind. Übungen der Reihe nach, dazu Wissen zum Nachlesen. */
@Composable
fun LearnScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val learn by c.settings.learn.collectAsState()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Snowboard lernen", onBack = { nav.pop() })
        PageScroll {
            ProgressCard(learn.mastered) { nav.push(Screen.SnowboardDrill(it.id)) }
            BandCourseCard()
            SectionTitle("Vor dem ersten Tag")
            AppCard {
                Text("Welcher Fuß ist vorne?", style = AppText.headline, color = AppColors.textPrimary)
                GroupPicker(learn.goofy, listOf(false to "Links (Regular)", true to "Rechts (Goofy)"), { goofy -> c.settings.updateLearn { it.copy(goofy = goofy) } })
                Text("Du weißt es nicht? Rutsch mit Socken über einen glatten Boden: Der Fuß, der von selbst vorne ist, kommt auch auf dem Board nach vorne. Beides ist gleich gut. Die Animationen richten sich danach.", fontSize = 13.sp, color = AppColors.textSecondary)
            }
            for (chapter in SnowboardCourse.chapters) ChapterCard(chapter)
            var number = 1
            for (stage in SnowboardCourse.stages) {
                StageCard(stage, number, learn.mastered) { nav.push(Screen.SnowboardDrill(it.id)) }
                number += stage.drills.size
            }
        }
    }
}

@Composable
private fun ProgressCard(mastered: Set<String>, open: (Drill) -> Unit) {
    val drills = SnowboardCourse.drills
    val done = drills.count { it.id in mastered }
    val next = SnowboardCourse.next(mastered)
    AppCard(fill = AppColors.cobaltSoft) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                Text(if (next == null) "Geschafft!" else "Dein Fortschritt", style = AppText.title, color = AppColors.textPrimary)
                Text(
                    if (next == null) "Alle ${drills.size} Übungen sitzen. Jetzt wird es mit jedem Tag auf dem Board besser." else "$done von ${drills.size} Übungen sitzen",
                    fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary,
                )
            }
            PercentRing(done.toDouble() / drills.size, 72.dp, 9.dp)
        }
        next?.let { PrimaryButton((if (done == 0) "Start: " else "Weiter: ") + it.title, icon = Icons.Filled.PlayArrow) { open(it) } }
    }
}

@Composable
private fun ChapterCard(chapter: Chapter) {
    FoldCard(chapter.title) {
        for ((title, text) in chapter.points) Column(Modifier.padding(vertical = Spacing.xs)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text(text, fontSize = 15.sp, color = AppColors.textSecondary)
        }
    }
}

@Composable
private fun StageCard(stage: Stage, firstNumber: Int, mastered: Set<String>, open: (Drill) -> Unit) {
    SectionTitle(stage.title) { Text(stage.place, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary) }
    stage.intro?.let { Text(it, fontSize = 15.sp, color = AppColors.textSecondary) }
    AppCard(padding = Spacing.m) {
        stage.drills.forEachIndexed { i, drill ->
            if (i > 0) HorizontalDivider(color = AppColors.stroke)
            val done = drill.id in mastered
            Row(
                Modifier.fillMaxWidth().semantics(mergeDescendants = true) { if (done) contentDescription = "Sitzt" }.pressable { open(drill) }.padding(vertical = Spacing.xs),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
            ) {
                Box(
                    Modifier.size(36.dp).background(if (done) AppColors.marker else AppColors.surface, CircleShape).border(1.5.dp, AppColors.outline, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    if (done) Icon(Icons.Filled.Check, null, tint = AppColors.ink, modifier = Modifier.size(20.dp))
                    else Text("${firstNumber + i}", fontSize = 15.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.textPrimary)
                }
                Column(Modifier.weight(1f)) {
                    Text(drill.title, fontSize = 16.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                    Text(drill.goal, fontSize = 13.sp, color = AppColors.textSecondary)
                }
                Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
            }
        }
    }
}
