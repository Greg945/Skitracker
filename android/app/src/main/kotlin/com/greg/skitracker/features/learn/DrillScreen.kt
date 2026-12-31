package com.greg.skitracker.features.learn

import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.learn.Drill
import com.greg.skitracker.core.learn.RiderState
import com.greg.skitracker.core.learn.SnowboardCourse
import com.greg.skitracker.core.learn.Viewpoint
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.features.element.PisteVideoCard

/** Eine Übung: Animation, Schritte, häufige Fehler, echtes Video und „Sitzt“. */
@Composable
fun DrillScreen(drillID: String) {
    val drill = SnowboardCourse.drill(drillID) ?: return
    // Neue Übung, neuer Zustand: Animation und Scrollposition beginnen vorne.
    key(drillID) { DrillContent(drill) }
}

@Composable
private fun DrillContent(drill: Drill) {
    val c = LocalContext.current.container
    val nav = navigator
    val learn by c.settings.learn.collectAsState()
    val index = SnowboardCourse.drills.indexOf(drill)
    val following = SnowboardCourse.drills.getOrNull(index + 1)
    val done = drill.id in learn.mastered
    fun openNext() {
        nav.pop()
        following?.let { next ->
            // Das Band geht mit, wenn es diese Übung gerade zeigt
            if (c.bandCourse.course.let { it.isOn && it.state.value.drill == drill }) c.bandCourse.select(next)
            nav.push(Screen.SnowboardDrill(next.id))
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(drill.title, onBack = { nav.pop() }) {
            Text("${index + 1} von ${SnowboardCourse.drills.size}", Modifier.padding(end = Spacing.m), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        PageScroll {
            Text(drill.goal, fontSize = 16.sp, color = AppColors.textPrimary)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                Icon(Icons.Filled.Place, null, tint = AppColors.accentText, modifier = Modifier.size(16.dp))
                Text(drill.terrain, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            }
            AnimationCard(drill, learn.goofy)
            BandCourseCard(drill)
            AppCard {
                Text("So geht es", style = AppText.headline, color = AppColors.textPrimary)
                drill.steps.forEachIndexed { i, step ->
                    Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        Text("${i + 1}", Modifier.width(18.dp), fontSize = 16.sp, fontWeight = FontWeight.ExtraBold, color = AppColors.accentText)
                        Text(step, fontSize = 16.sp, color = AppColors.textPrimary)
                    }
                }
            }
            AppCard {
                Text("Wenn es nicht klappt", style = AppText.headline, color = AppColors.textPrimary)
                for (m in drill.mistakes) Column(Modifier.padding(vertical = Spacing.xxs)) {
                    Text(m.problem, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                    Text(m.fix, fontSize = 15.sp, color = AppColors.textSecondary)
                }
            }
            AppCard(fill = if (done) AppColors.markerSoft else AppColors.surface) {
                Text(if (done) "Sitzt!" else "Sitzt die Übung?", style = AppText.headline, color = AppColors.textPrimary)
                Text(drill.mastered, fontSize = 15.sp, color = AppColors.textSecondary)
                if (!done) PrimaryButton("Ja, sitzt", icon = Icons.Filled.Check) {
                    c.settings.updateLearn { it.copy(mastered = it.mastered + drill.id) }
                } else {
                    if (following != null) PrimaryButton("Weiter: ${following.title}") { openNext() }
                    SecondaryButton("Nochmal üben", Modifier.fillMaxWidth(), Icons.AutoMirrored.Filled.Undo) {
                        c.settings.updateLearn { it.copy(mastered = it.mastered - drill.id) }
                    }
                }
            }
            // Nur Ergänzung: Erklären soll die Animation, das Video braucht Netz.
            drill.video?.let { PisteVideoCard(it, heading = "Zum Vergleich: echtes Video", label = it.title, note = drill.videoLanguage) }
        }
    }
}

@Composable
private fun AnimationCard(drill: Drill, goofy: Boolean) {
    val course = LocalContext.current.container.bandCourse.course
    val band by course.state.collectAsState()
    var variant by remember { mutableStateOf(0) }
    val onBand = drill.variants.isNotEmpty() && band.drill == drill && band.phase != com.greg.skitracker.core.band.BandCourse.Phase.OFF
    // Fassung hier und Teil am Band laufen zusammen
    LaunchedEffect(onBand, band.part) { if (onBand) variant = band.part }
    val motion = drill.motions[variant]
    val context = LocalContext.current
    // Wer Animationen am Handy ausgeschaltet hat, bekommt ein Standbild und startet selbst.
    val animate = remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f }
    var playing by remember { mutableStateOf(animate) }
    var slow by remember { mutableStateOf(false) }
    var view by remember { mutableStateOf(drill.motion.bestView) }
    val time = remember { mutableFloatStateOf(0f) }
    LaunchedEffect(playing, slow, motion) {
        if (!playing) return@LaunchedEffect
        var last = withFrameNanos { it }
        while (true) withFrameNanos { now ->
            val t = time.floatValue + minOf((now - last) / 1e9f, 0.1f) * if (slow) 0.4f else 1f
            last = now
            time.floatValue = if (t >= motion.duration) 0f else t
        }
    }
    val caption by remember(motion) { derivedStateOf { motion.caption(time.floatValue.toDouble()) } }
    val engaged by remember(motion) { derivedStateOf { motion.state(time.floatValue.toDouble()).engaged } }
    val weight by remember(motion) {
        derivedStateOf {
            val s = motion.state(time.floatValue.toDouble())
            // Bei Switch ist der Fuß am Tail vorne.
            val ahead = if (motion.isSwitch(time.floatValue.toDouble())) -s.weight else s.weight
            when (s.support) {
                RiderState.Support.AIR -> "keins"
                RiderState.Support.SEAT -> "Po"
                RiderState.Support.BACK -> "Rücken"
                RiderState.Support.KNEES -> "Knie"
                RiderState.Support.FEET -> if (ahead > LOADED) "vorne" else if (ahead < -LOADED) "hinten" else "beide Füße"
            }
        }
    }

    val grounded by remember(motion) { derivedStateOf { motion.state(time.floatValue.toDouble()).support != RiderState.Support.AIR } }
    val sides = remember(motion, view, goofy) { Sides(motion, view, goofy) }

    AppCard(padding = Spacing.s) {
        if (drill.variants.isNotEmpty()) GroupPicker(variant, drill.variants.mapIndexed { i, v -> i to v.title }, { variant = it; time.floatValue = 0f; playing = animate; if (onBand) course.select(drill, it) })
        DrillScene(
            motion, { time.floatValue }, view, goofy,
            Modifier.fillMaxWidth().height(290.dp).clip(RoundedCornerShape(Radius.m)).semantics { contentDescription = "Animation: ${drill.title}. $caption" },
        )
        // Immer zwei Zeilen hoch, sonst springen die Knöpfe darunter.
        Text(caption, Modifier.fillMaxWidth().padding(horizontal = Spacing.s), fontSize = 16.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary, minLines = 2)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            DiagramTile(
                when (engaged) { RiderState.Edge.HEEL -> "Fersenkante"; RiderState.Edge.TOE -> "Zehenkante"; RiderState.Edge.FLAT -> if (grounded) "Board flach" else "In der Luft" },
                when (engaged) { RiderState.Edge.HEEL -> AppColors.violetDeep; RiderState.Edge.TOE -> AppColors.accentText; RiderState.Edge.FLAT -> AppColors.textSecondary },
                Modifier.weight(1f),
            ) { EdgeDiagram(motion, { time.floatValue }, sides, it) }
            DiagramTile("Gewicht: $weight", AppColors.textPrimary, Modifier.weight(1f)) { PressureDiagram(motion, { time.floatValue }, sides, goofy, it) }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            RoundIconButton(if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playing) "Anhalten" else "Abspielen", { playing = !playing })
            Slider(
                time.floatValue, { playing = false; time.floatValue = it }, Modifier.weight(1f).semantics { contentDescription = "Stelle in der Animation" },
                valueRange = 0f..motion.duration.toFloat(),
                colors = SliderDefaults.colors(thumbColor = AppColors.cobalt, activeTrackColor = AppColors.cobalt, inactiveTrackColor = AppColors.cobaltSoft),
            )
            Box(
                Modifier.height(44.dp).background(if (slow) AppColors.marker else AppColors.field, CircleShape).pressable { slow = !slow }.padding(horizontal = Spacing.m),
                contentAlignment = Alignment.Center,
            ) { Text("Zeitlupe", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = if (slow) AppColors.ink else AppColors.textSecondary) }
        }
        GroupPicker(view, Viewpoint.entries.map { it to it.title }, { view = it })
    }
    Text(
        "Grüne Spitze: Nose, das vordere Ende. Farbige Kante: hält im Schnee. Grüner Schuh und roter Punkt: hier steht dein Gewicht. Gepunktete Linie: dein Blick.",
        fontSize = 13.sp, color = AppColors.textSecondary,
    )
}

/** Kleine Zeichnung mit ihrer Aussage darunter. */
@Composable
private fun DiagramTile(label: String, color: Color, modifier: Modifier, drawing: @Composable (Modifier) -> Unit) {
    Column(modifier.background(AppColors.gradient(AppColors.field), RoundedCornerShape(Radius.s)).padding(Spacing.s), horizontalAlignment = Alignment.CenterHorizontally) {
        drawing(Modifier.fillMaxWidth().height(68.dp))
        Text(label, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = color, maxLines = 1)
    }
}
