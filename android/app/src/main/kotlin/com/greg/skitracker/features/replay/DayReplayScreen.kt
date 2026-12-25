package com.greg.skitracker.features.replay

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.DayTimeline
import androidx.compose.material.icons.filled.DownhillSkiing
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.activityTitle
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.icon
import com.greg.skitracker.features.history.rememberDayData
import com.greg.skitracker.features.map.ResortMap
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.max
import kotlin.math.min

private val factors = listOf("60×" to 60.0, "120×" to 120.0, "300×" to 300.0, "900×" to 900.0)
private val clock = DateTimeFormatter.ofPattern("HH:mm:ss")

/**
 * Tag-Replay (wie `DayReplayView.swift`): Der gespeicherte Tag läuft im Zeitraffer auf der Karte ab,
 * mit Uhrzeit, Tempo, Höhe und Piste bzw. Lift. Schieberegler zum Springen.
 */
@Composable
fun DayReplayScreen(dayID: String) {
    val c = LocalContext.current.container
    val nav = navigator
    val data = rememberDayData(dayID)
    var time by remember { mutableDoubleStateOf(0.0) }
    var playing by remember { mutableStateOf(false) }
    var factor by remember { mutableDoubleStateOf(120.0) }
    DisposableEffect(Unit) { onDispose { playing = false } }

    val points = data?.points.orEmpty()
    val duration = if (points.size >= 2) points.last().timestamp - points.first().timestamp else 0.0

    LaunchedEffect(playing, factor) {
        while (playing) {
            delay(50)
            // Pausen laufen zehnmal so schnell: Beim Mittagessen gibt es nichts zu sehen.
            val segs = data?.segments.orEmpty()
            val resting = points.isNotEmpty() && DayTimeline.segment(DayTimeline.index(points.first().timestamp + time, points), segs)?.kind == SegmentKind.PAUSE
            time = min(time + 0.05 * factor * (if (resting) 10 else 1), duration)
            if (time >= duration) playing = false
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Tag abspielen", onBack = { nav.pop() })
        val day = data?.day
        val resort = day?.let { c.resort(it.resortID) ?: c.defaultResort }
        when {
            data == null -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = AppColors.accent)
            }
            resort == null || points.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("Für diesen Tag gibt es keine Karte.", color = AppColors.textSecondary)
            }
            else -> Box(Modifier.fillMaxSize()) {
                val index = DayTimeline.index(points.first().timestamp + time, points)
                val p = points[index]
                val track = remember(data) { MapTrack(points, data.segments, points.size) }
                ResortMap(resort, Modifier.fillMaxSize(), track = track, fitToTrack = true, marker = p.coordinate)
                val segment = DayTimeline.segment(index, data.segments)
                Column(
                    Modifier.align(Alignment.BottomCenter).padding(Spacing.l).fillMaxWidth()
                        .background(AppColors.surfaceRaised.copy(alpha = 0.95f), RoundedCornerShape(Radius.l))
                        .padding(Spacing.l),
                    verticalArrangement = Arrangement.spacedBy(Spacing.s),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            clock.format(Instant.ofEpochMilli((p.timestamp * 1000).toLong()).atZone(ZoneId.systemDefault())),
                            style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = AppColors.textPrimary,
                        )
                        Spacer(Modifier.weight(1f))
                        if (segment != null) {
                            Icon(segment.kind.icon, null, tint = segment.kind.color, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(Spacing.xs))
                            Text(
                                segment.primaryKey?.let { resort.titleForGroup(it) } ?: segment.kind.activityTitle,
                                color = segment.kind.color, fontWeight = FontWeight.SemiBold, maxLines = 1,
                                style = MaterialTheme.typography.bodyMedium,
                            )
                        }
                    }
                    Row {
                        Label(Icons.Filled.Speed, Format.speed(p.speed))
                        Spacer(Modifier.weight(1f))
                        Label(Icons.Filled.Landscape, Format.altitude(p.altitude))
                        Spacer(Modifier.weight(1f))
                        Label(Icons.Filled.DownhillSkiing, Format.runs(data.segments.count { it.kind == SegmentKind.RUN && it.start <= p.timestamp }) + " bis hier")
                    }
                    com.greg.skitracker.designsystem.SegmentTimeline(data.segments)
                    Slider(
                        value = time.toFloat(), onValueChange = { time = it.toDouble() },
                        valueRange = 0f..max(duration, 1.0).toFloat(),
                        colors = SliderDefaults.colors(thumbColor = AppColors.accent, activeTrackColor = AppColors.accent),
                    )
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        FilledIconButton(
                            onClick = { if (time >= duration) time = 0.0; playing = !playing },
                            shape = CircleShape,
                            colors = IconButtonDefaults.filledIconButtonColors(containerColor = AppColors.accent),
                        ) {
                            Icon(if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playing) "Pause" else "Abspielen")
                        }
                        SingleChoiceSegmentedButtonRow(Modifier.weight(1f)) {
                            factors.forEachIndexed { i, (label, value) ->
                                SegmentedButton(
                                    selected = factor == value, onClick = { factor = value },
                                    shape = SegmentedButtonDefaults.itemShape(i, factors.size),
                                ) { Text(label, style = MaterialTheme.typography.labelMedium) }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Label(icon: ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = AppColors.textSecondary, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(Spacing.xs))
        Text(text, color = AppColors.textSecondary, style = MaterialTheme.typography.bodyMedium)
    }
}
