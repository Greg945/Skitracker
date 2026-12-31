package com.greg.skitracker.features.learn

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Watch
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.container
import com.greg.skitracker.core.band.BandCourse
import com.greg.skitracker.core.band.BandFace
import com.greg.skitracker.core.band.CourseInput
import com.greg.skitracker.core.learn.Drill
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing

/** Schalter „Übungen auf dem Band“ und was dort gerade zu sehen ist. Nur im Modus „Anzeige“ des Huawei Bands. [drill]: auf der Seite dieser Übung. */
@Composable
internal fun BandCourseCard(drill: Drill? = null) {
    val c = LocalContext.current.container
    val source by c.settings.source.collectAsState()
    if (!source.bandDisplay) return
    val service = c.bandCourse
    val state by service.course.state.collectAsState()
    val installed = remember { c.bandDisplay.isInstalled }
    val on = source.bandCourse
    AppCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Column(Modifier.weight(1f)) {
                Text("Übungen auf dem Band", style = AppText.headline, color = AppColors.textPrimary)
                if (!on) Text("Das Huawei Band zeigt die Animation als Zifferblatt.", fontSize = 13.sp, color = AppColors.textSecondary)
            }
            Switch(
                on, { service.setOn(it, drill) }, Modifier.semantics { contentDescription = "Übungen auf dem Band" }, enabled = installed || on,
                colors = SwitchDefaults.colors(checkedTrackColor = AppColors.cobalt),
            )
        }
        if (!installed) Text("„Gadgetbridge IMU“ ist auf diesem Handy nicht installiert.", fontSize = 13.sp, color = AppColors.textSecondary)
        if (!on) return@AppCard
        if (drill != null && state.drill != drill) {
            Text("Gerade am Band: ${state.number}. ${state.drill.title}", fontSize = 15.sp, color = AppColors.textSecondary)
            SecondaryButton("Diese Übung zeigen", icon = Icons.Filled.Watch) { service.select(drill) }
            return@AppCard
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Column(Modifier.weight(1f)) {
                if (drill == null) Text("${state.number}. ${state.drill.title}", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                Text(status(state), fontSize = 14.sp, color = AppColors.textSecondary)
            }
            if (drill == null) {
                RoundIconButton(Icons.Filled.ChevronLeft, "Vorige Übung", { service.input(CourseInput.PREVIOUS) })
                RoundIconButton(Icons.Filled.ChevronRight, "Nächste Übung", { service.input(CourseInput.NEXT) })
            }
        }
        state.progress?.let { p -> LinearProgressIndicator({ p / 100f }, Modifier.fillMaxWidth(), color = AppColors.cobalt, trackColor = AppColors.cobaltSoft) }
        // Mit Fassungen steht der Umschalter schon über der Animation
        if (state.parts.size > 1 && (drill == null || drill.variants.isEmpty()))
            GroupPicker(state.part, state.parts.mapIndexed { i, p -> i to p.title }, { service.select(state.drill, it) })
        state.problem?.let {
            Banner(it)
            SecondaryButton("Nochmal versuchen", icon = Icons.Filled.Refresh) { service.course.retry() }
        }
        if (state.inTheWay.isNotEmpty()) InTheWay(state.inTheWay) { service.course.approveDeletion(it.id) }
        if (drill == null) Text(
            "Am Band in der Musik-Ansicht: Lauter und Leiser wechseln die Übung, Play/Pause den Teil. Während eine Animation lädt, stehen die Live-Werte am Band still.",
            fontSize = 13.sp, color = AppColors.textSecondary,
        )
    }
}

private fun status(s: BandCourse.State): String = when (s.phase) {
    BandCourse.Phase.OFF, BandCourse.Phase.CHECKING -> "Fragt das Band ab …"
    BandCourse.Phase.LOADING -> "Animation lädt" + (s.progress?.let { " · $it %" } ?: " …")
    BandCourse.Phase.PRELOADING -> (if (s.parts.size > 1) "Der zweite Teil lädt" else "Zu sehen, die nächste lädt schon") + (s.progress?.let { " · $it %" } ?: " …")
    BandCourse.Phase.READY -> "Am Band zu sehen"
    BandCourse.Phase.PROBLEM -> "Nicht am Band"
}

/** Fremde Zifferblätter löscht die App nur, wenn der Nutzer genau dieses bestätigt. */
@Composable
private fun InTheWay(faces: List<BandFace>, delete: (BandFace) -> Unit) {
    var asking by remember { mutableStateOf<BandFace?>(null) }
    fun name(f: BandFace) = f.name.ifBlank { "Ohne Namen" }
    Text("Für zwei Animationen fehlt am Band Platz. Diese Zifferblätter stammen nicht von Skitracker:", fontSize = 14.sp, color = AppColors.textSecondary)
    for (f in faces) SecondaryButton("„${name(f)}“ löschen", icon = Icons.Filled.Delete, tint = AppColors.danger) { asking = f }
    asking?.let { f ->
        AlertDialog(
            onDismissRequest = { asking = null },
            title = { Text("„${name(f)}“ vom Band löschen?") },
            text = { Text("Dieses Zifferblatt hat nicht Skitracker installiert. Skitracker kann es nicht wiederherstellen.") },
            confirmButton = { TextButton({ asking = null; delete(f) }) { Text("Löschen", color = AppColors.danger) } },
            dismissButton = { TextButton({ asking = null }) { Text("Behalten") } },
        )
    }
}
