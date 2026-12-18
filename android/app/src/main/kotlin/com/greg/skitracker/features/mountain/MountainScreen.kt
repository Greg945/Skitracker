package com.greg.skitracker.features.mountain

import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.HourglassBottom
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.PisteCollection
import com.greg.skitracker.core.geo.PlanProjection
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Dot
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.ProgressRing
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.ValueRow
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.features.map.rememberMyLocation
import com.greg.skitracker.features.season.rememberSeasonTotals
import com.greg.skitracker.features.weather.WeatherCard
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** Berg: Pistenplan, Wetter, Pisten-Sammlung, Wartezeiten, deine Pisten und Lifte (wie `MountainView.swift`). */
@Composable
fun MountainScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val resort = c.defaultResort
    val totals = rememberSeasonTotals()
    Column(
        Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()).padding(Spacing.l),
        verticalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(resort?.manifest?.name ?: "Berg", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.SemiBold, color = AppColors.textPrimary)
            Spacer(Modifier.weight(1f))
            IconButton(onClick = { nav.push(Screen.Settings) }) { Icon(Icons.Filled.Settings, "Einstellungen", tint = AppColors.textPrimary) }
        }
        if (resort == null) {
            Text("Keine Kartendaten", color = AppColors.textSecondary)
            return@Column
        }
        LinkCard(Icons.Filled.Map, "Pistenplan", "Zoombar, mit deinem Standort") { nav.push(Screen.PistePlan) }
        WeatherCard()
        totals?.collection?.let { col ->
            AppCard(onClick = { nav.push(Screen.PisteCollection) }) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                    Box(contentAlignment = Alignment.Center) {
                        ProgressRing(col.progress)
                        Text("${(col.progress * 100).roundToInt()} %", style = MaterialTheme.typography.labelMedium, color = AppColors.textPrimary)
                    }
                    Column(Modifier.weight(1f)) {
                        Text("Pisten-Sammlung", fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                        Text("${col.drivenCount} von ${col.items.size} Pisten", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
                    }
                    Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
                }
            }
        }
        totals?.waits?.takeIf { it.liftRides > 0 }?.let { w ->
            LinkCard(Icons.Filled.HourglassBottom, "Wartezeiten", "an ${w.liftRides} Liftfahrten angestanden") { nav.push(Screen.WaitTimes) }
        }
        val pistes = totals?.records?.pistes.orEmpty().entries.sortedByDescending { it.value.count }
        val lifts = totals?.records?.lifts.orEmpty().entries.sortedByDescending { it.value }
        if (pistes.isNotEmpty() || lifts.isNotEmpty()) {
            AppCard {
                SectionTitle("Deine Pisten und Lifte")
                for ((key, best) in pistes.take(15)) {
                    Row(Modifier.fillMaxWidth().clickable { nav.push(Screen.Element(key)) }, verticalAlignment = Alignment.CenterVertically) {
                        resort.pisteForGroup(key)?.let { Dot(it.difficulty.color) }
                        Spacer(Modifier.width(Spacing.s))
                        ValueRow(resort.titleForGroup(key), "${best.count}×", Modifier.weight(1f))
                    }
                }
                for ((key, count) in lifts.take(15)) {
                    Row(Modifier.fillMaxWidth().clickable { nav.push(Screen.Element(key)) }, verticalAlignment = Alignment.CenterVertically) {
                        Dot(AppColors.lift)
                        Spacer(Modifier.width(Spacing.s))
                        ValueRow(resort.titleForGroup(key), "${count}×", Modifier.weight(1f))
                    }
                }
            }
        }
        Text(resort.manifest.attribution, style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
    }
}

@Composable
private fun LinkCard(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, subtitle: String, onClick: () -> Unit) {
    AppCard(onClick = onClick) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            Icon(icon, null, Modifier.size(28.dp), tint = AppColors.accent)
            Column(Modifier.weight(1f)) {
                Text(title, fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                Text(subtitle, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
            }
            Icon(Icons.Filled.ChevronRight, null, tint = AppColors.textTertiary)
        }
    }
}

/** Pisten-Sammlung: alle Pisten nach Farbe, gefahren oder nicht, dazu Abzeichen. */
@Composable
fun PisteCollectionScreen() {
    val nav = navigator
    val totals = rememberSeasonTotals()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Pisten-Sammlung", onBack = { nav.pop() })
        val col = totals?.collection
        if (col == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.accent) }
            return@Column
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            AppCard {
                Text("${col.drivenCount} von ${col.items.size} Pisten gefahren", fontWeight = FontWeight.Medium, color = AppColors.textPrimary)
                SectionTitle("Abzeichen")
                for (b in col.badges) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
                        Icon(if (b.achieved) Icons.Filled.Verified else Icons.Filled.Lock, null, tint = if (b.achieved) AppColors.record else AppColors.textTertiary)
                        Column(Modifier.weight(1f)) {
                            Text(b.title, fontWeight = FontWeight.Medium, color = if (b.achieved) AppColors.textPrimary else AppColors.textSecondary)
                            Text(b.detail, style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
                        }
                        b.progress?.let { if (!b.achieved) Text("${(it * 100).roundToInt()} %", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary) }
                    }
                }
            }
            for (level in PisteCollection.Level.entries) {
                val items = col.items(level)
                if (items.isEmpty()) continue
                AppCard {
                    SectionTitle(
                        when (level) {
                            PisteCollection.Level.BLUE -> "Blau"
                            PisteCollection.Level.RED -> "Rot"
                            PisteCollection.Level.BLACK -> "Schwarz"
                            PisteCollection.Level.ROUTE -> "Skirouten"
                        },
                    ) { Text("${items.count { it.driven }}/${items.size}", color = AppColors.textSecondary) }
                    for (item in items) {
                        Row(Modifier.fillMaxWidth().clickable { nav.push(Screen.Element(item.key)) }.padding(vertical = Spacing.xxs), verticalAlignment = Alignment.CenterVertically) {
                            Dot(if (item.driven) item.difficulty.color else AppColors.snowShade)
                            Spacer(Modifier.width(Spacing.s))
                            Text(item.title, Modifier.weight(1f), color = if (item.driven) AppColors.textPrimary else AppColors.textTertiary)
                            if (item.driven) Text("${item.count}×", color = AppColors.textSecondary)
                        }
                    }
                }
            }
        }
    }
}

/** Wartezeiten an den Liften: nach Lift und nach Uhrzeit. */
@Composable
fun WaitTimesScreen() {
    val c = LocalContext.current.container
    val nav = navigator
    val totals = rememberSeasonTotals()
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Wartezeiten", onBack = { nav.pop() })
        val w = totals?.waits ?: return@Column
        val resort = c.defaultResort
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(Spacing.l), verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
            AppCard {
                ValueRow("Angestanden insgesamt", Format.duration(w.total))
                ValueRow("Liftfahrten", "${w.liftRides}")
                val quiet = w.quietestHours()
                if (quiet.isNotEmpty()) ValueRow("Ruhigste Zeit", quiet.joinToString(", ") { "$it–${it + 1} Uhr" })
            }
            if (w.byHour.isNotEmpty()) {
                AppCard {
                    SectionTitle("Nach Uhrzeit (Ø)")
                    HourBars(w.byHour)
                }
            }
            AppCard {
                SectionTitle("Nach Lift")
                for (l in w.lifts) {
                    Row(Modifier.fillMaxWidth().clickable { nav.push(Screen.Element(l.key)) }) {
                        ValueRow(resort?.titleForGroup(l.key) ?: l.key, "Ø ${Format.duration(l.average)} · ${l.count}×")
                    }
                }
            }
        }
    }
}

@Composable
private fun HourBars(byHour: Map<Int, Double>) {
    val hours = (8..17).toList()
    val max = (byHour.values.maxOrNull() ?: 1.0).coerceAtLeast(1.0)
    Row(Modifier.fillMaxWidth().height(120.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (h in hours) {
            val v = byHour[h] ?: 0.0
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.fillMaxWidth().height((90 * v / max).dp.coerceAtLeast(2.dp)).clip(RoundedCornerShape(3.dp)).background(AppColors.queue.copy(alpha = if (v > 0) 0.8f else 0.15f)))
                Text("$h", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
            }
        }
    }
}

/** Pistenplan als zoombares Bild, mit deinem Standort (Passpunkte aus `<id>.pistenplan.json`). */
@Composable
fun PistePlanScreen() {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val resort = c.defaultResort
    val image by produceState<Pair<ImageBitmap, PlanProjection?>?>(null, resort?.id) {
        value = resort?.let { r ->
            withContext(Dispatchers.IO) {
                val file = c.assets.pistePlanImage(r.id) ?: return@withContext null
                val bmp = BitmapFactory.decodeFile(file.absolutePath) ?: return@withContext null
                bmp.asImageBitmap() to c.assets.planGeoreference(r.id)?.let { PlanProjection.create(it) }
            }
        }
    }
    val me = rememberMyLocation(context)
    var scale by remember { mutableFloatStateOf(1f) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var boxSize by remember { mutableStateOf(IntSize.Zero) }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader("Pistenplan", onBack = { nav.pop() })
        val (bmp, projection) = image ?: run {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.accent) }
            return@Column
        }
        Box(
            Modifier.fillMaxSize().background(Color.Black).onSizeChanged { boxSize = it }
                .pointerInput(Unit) {
                    detectTransformGestures { _, pan, zoom, _ ->
                        scale = (scale * zoom).coerceIn(1f, 8f)
                        offset += pan
                    }
                },
        ) {
            Box(Modifier.fillMaxSize().graphicsLayer { scaleX = scale; scaleY = scale; translationX = offset.x; translationY = offset.y }) {
                Image(bmp, "Pistenplan", Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
                val p = me
                if (p != null && projection != null && projection.covers(p) && boxSize.width > 0) {
                    val ip = projection.imagePoint(p)
                    val g = projection.georeference
                    Canvas(Modifier.fillMaxSize()) {
                        // Bild ist mit „Fit“ eingepasst: Maßstab und Rand wie ContentScale.Fit.
                        val s = minOf(size.width / g.width.toFloat(), size.height / g.height.toFloat())
                        val dx = (size.width - g.width.toFloat() * s) / 2
                        val dy = (size.height - g.height.toFloat() * s) / 2
                        val center = Offset(dx + ip.x.toFloat() * s, dy + ip.y.toFloat() * s)
                        drawCircle(Color(0x331C7ED6), 18.dp.toPx() / scale, center)
                        drawCircle(Color.White, 8.dp.toPx() / scale, center)
                        drawCircle(Color(0xFF1C7ED6), 6.dp.toPx() / scale, center)
                    }
                }
            }
        }
    }
}
