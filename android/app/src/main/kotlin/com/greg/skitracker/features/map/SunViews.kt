package com.greg.skitracker.features.map

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.DarkMode
import androidx.compose.material.icons.filled.FilterDrama
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.filled.WbTwilight
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import com.greg.skitracker.app.container
import com.greg.skitracker.core.sun.SunCover
import com.greg.skitracker.core.sun.SunDay
import com.greg.skitracker.core.sun.SunService
import com.greg.skitracker.core.sun.SunSnapshot
import com.greg.skitracker.core.sun.SunText
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.RoundIconButton
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatGrid
import com.greg.skitracker.designsystem.Sticker
import com.greg.skitracker.designsystem.sticker
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import kotlin.math.roundToInt

/** Hält Sonnenstand und Wetter aktuell, solange die Ansicht sichtbar, die Ebene an und die App im Vordergrund ist. */
@Composable
fun SunUpdates() {
    val c = LocalContext.current.container
    val sun = c.sun
    val on by sun.isOn.collectAsState()
    val source by c.settings.source.collectAsState()
    val usesWeather = source.sunWeather
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(on, usesWeather, lifecycle) {
        if (on) lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            // Lädt höchstens stündlich; ohne Netz bleibt der letzte Stand.
            if (usesWeather) launch {
                while (true) {
                    c.weather.refresh()
                    delay((SunService.REFRESH_INTERVAL * 1000).toLong())
                }
            }
            sun.run()
        }
    }
}

/** Wolken oder Nebel zu dieser Zeit; null auch, wenn das Wetter laut Einstellung nicht mitzählt. */
@Composable
private fun sunCover(date: Double): SunCover? {
    val c = LocalContext.current.container
    val weather by c.weather.weather.collectAsState()
    val source by c.settings.source.collectAsState()
    return if (source.sunWeather) SunService.cover(weather, date, c.sun.now) else null
}

/** Sonnige Pisten für Karte und Pistenplan; null, wenn die Ebene aus ist oder Wolken die Sonne verdecken. */
@Composable
fun rememberSunOverlay(): SunSnapshot? {
    val sun = LocalContext.current.container.sun
    val on by sun.isOn.collectAsState()
    val snapshot by sun.snapshot.collectAsState()
    val s = snapshot ?: return null
    return if (on && sunCover(s.date) == null) s else null
}

/** Knopf „Sonne auf den Pisten“ (Karte und Pistenplan). */
@Composable
fun SunButton(dark: Boolean = false, inMenu: Boolean = false) {
    val sun = LocalContext.current.container.sun
    val on by sun.isOn.collectAsState()
    if (inMenu) com.greg.skitracker.designsystem.MapLayerToggle("Sonne auf den Pisten", Icons.Filled.WbSunny, on) { sun.setOn(it) }
    else RoundIconButton(
        if (on) Icons.Filled.WbSunny else Icons.Outlined.WbSunny,
        if (on) "Sonne auf den Pisten: an" else "Sonne auf den Pisten: aus",
        { sun.setOn(!on) },
        tint = if (on) AppColors.accent else AppColors.textPrimary,
        dark = dark,
    )
}

/**
 * „91 Pisten sonnig“, bei Wolken und nach Sonnenuntergang ein ehrlicher Hinweis. Antippen öffnet und
 * schließt den Zeitregler; dann steht die gewählte Uhrzeit davor.
 */
@Composable
fun SunChip() {
    val c = LocalContext.current.container
    val sun = c.sun
    val on by sun.isOn.collectAsState()
    val snapshot by sun.snapshot.collectAsState()
    val preview by sun.preview.collectAsState()
    val s = snapshot
    if (!on || s == null) return
    val count = s.sunnyGroups.size
    val p = preview
    val cover = sunCover(p ?: sun.now)
    val (text, icon) = when {
        p != null -> when (cover) {
            SunCover.CLOUDS -> "${SunText.time(p)} Uhr: bewölkt" to Icons.Filled.Cloud
            SunCover.FOG -> "${SunText.time(p)} Uhr: Nebel" to Icons.Filled.Cloud
            null -> "${SunText.time(p)} Uhr: $count sonnig" to Icons.Filled.WbSunny
        }
        s.sun.elevation <= 0 -> "Sonne ist weg" to Icons.Filled.DarkMode
        cover != null -> (if (cover == SunCover.FOG) "Nebel" else "Bewölkt") to Icons.Filled.Cloud
        else -> (if (count == 1) "1 Piste sonnig" else "$count Pisten sonnig") to Icons.Filled.WbSunny
    }
    Row(
        Modifier.padding(end = 2.dp, bottom = 2.dp).sticker(CircleShape, AppColors.surface, offset = 2.dp)
            .clickable { if (p == null) sun.openPreview() else sun.closePreview() }
            .padding(horizontal = Spacing.m, vertical = Spacing.xs + 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
    ) {
        Icon(icon, null, Modifier.size(14.dp), tint = AppColors.textSecondary)
        Text(text, fontSize = 12.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
        Icon(if (p == null) Icons.Filled.Tune else Icons.Filled.Close, if (p == null) "Zeitregler öffnen" else "Wieder jetzt zeigen",
            Modifier.size(14.dp), tint = AppColors.textSecondary)
    }
}

/** Zeitregler: Uhrzeit von Sonnenaufgang bis -untergang schieben. Nur sichtbar, wenn eine Uhrzeit gewählt ist. */
@Composable
fun SunTimePanel(modifier: Modifier = Modifier) {
    val sun = LocalContext.current.container.sun
    val on by sun.isOn.collectAsState()
    val preview by sun.preview.collectAsState()
    val p = preview ?: return
    val day = sun.daylight ?: return
    if (!on) return
    AppCard(modifier, padding = Spacing.m) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            BigNumber(SunText.time(p), "Uhr", style = AppText.metric)
            Spacer(Modifier.weight(1f))
            TextButton(onClick = { sun.closePreview() }) { Text("Jetzt", fontWeight = FontWeight.Bold, color = AppColors.cobalt) }
        }
        Slider(
            value = (p - day.start).coerceIn(0.0, day.duration).toFloat(),
            onValueChange = { sun.select(day.start + it) },
            valueRange = 0f..day.duration.toFloat(),
            colors = SliderDefaults.colors(thumbColor = AppColors.accent, activeTrackColor = AppColors.accent),
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.WbTwilight, null, Modifier.size(14.dp), tint = AppColors.textSecondary)
            Text(" ${SunText.time(day.start)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text("${SunText.time(day.end)} ", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
            Icon(Icons.Filled.WbTwilight, null, Modifier.size(14.dp), tint = AppColors.textSecondary)
        }
    }
}

/** Sonnenzeiten im Kopf des Pistenblatts: „Sonnig 11:20–16:05 Uhr“. */
@Composable
fun SunWindowsLabel(day: SunDay) {
    Row(
        Modifier.background(if (day.windows.isEmpty()) AppColors.field else AppColors.marker, RoundedCornerShape(Radius.s))
            .padding(horizontal = Spacing.m, vertical = Spacing.s),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.s),
    ) {
        Icon(if (day.windows.isEmpty()) Icons.Filled.FilterDrama else Icons.Filled.WbSunny, null, Modifier.size(16.dp), tint = AppColors.ink)
        Text(SunText.windows(day), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.ink)
    }
}

/** Abschnitt „Sonne heute“ im Pistenblatt: was gerade gilt, der Tag als Balken und die Sonnenzeiten. */
@Composable
fun SunSection(day: SunDay) {
    val c = LocalContext.current.container
    val sun = c.sun
    val preview by sun.preview.collectAsState()
    val now = sun.now
    val shown = preview ?: now
    // Nur wenn die Piste dann sonst in der Sonne läge (nachts oder im Schatten verdecken Wolken nichts)
    val cover = sunCover(shown).takeIf { day.isSunny(shown) }
    AppCard {
        SectionTitle("Sonne heute")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Icon(if (day.isSunny(shown) && cover == null) Icons.Filled.WbSunny else Icons.Filled.FilterDrama, null, Modifier.size(18.dp), tint = AppColors.textPrimary)
            Text(cover?.let { SunText.covered(it, preview) } ?: SunText.status(day, now, preview), fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
        }
        if (day.shares.isNotEmpty()) SunDayBar(day, shown, Modifier.padding(vertical = Spacing.s))
        StatGrid(
            listOf(
                "Sonne heute" to Format.hoursMinutes(day.total),
                (if (preview == null) "Jetzt in der Sonne" else "Dann in der Sonne") to "${if (cover != null) 0 else (day.share(shown) * 100).roundToInt()} %",
            ),
            columns = 2,
        )
        Text(
            "Sonnenzeiten berechnet aus Sonnenstand und Bergschatten, ohne Wolken. Sonnig heißt: mindestens die halbe Piste liegt in der Sonne.",
            Modifier.padding(top = Spacing.s), fontSize = 12.sp, color = AppColors.textSecondary,
        )
    }
}

/** Der Tag von Sonnenaufgang bis -untergang: Höhe = Anteil der Piste in der Sonne, Strich = jetzt bzw. gewählte Uhrzeit. */
@Composable
fun SunDayBar(day: SunDay, now: Double, modifier: Modifier = Modifier) {
    val density = LocalDensity.current
    val labelPaint = remember(density) {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            textSize = with(density) { 11.sp.toPx() }
            color = AppColors.textSecondary.toArgb()
            typeface = android.graphics.Typeface.create(android.graphics.Typeface.DEFAULT, android.graphics.Typeface.BOLD)
        }
    }
    Canvas(modifier.fillMaxWidth().height(66.dp)) {
        val labelH = 18.dp.toPx()
        val plotH = size.height - labelH
        val length = day.end - day.start
        fun x(t: Double) = (size.width * (t - day.start) / length).toFloat()
        val r = CornerRadius(Radius.s.toPx())
        val inset = 1.dp.toPx()
        drawRoundRect(AppColors.field, Offset(inset, inset), Size(size.width - 2 * inset, plotH - 2 * inset), r)
        clipRect(inset, inset, size.width - inset, plotH - inset) {
            val w = size.width / day.shares.size
            day.shares.forEachIndexed { i, share ->
                if (share > 0) {
                    val h = (plotH * share).toFloat()
                    drawRect(AppColors.sunMark, Offset(i * w, plotH - h), Size(w + 0.5f, h))
                }
            }
        }
        drawRoundRect(AppColors.outline, Offset(inset, inset), Size(size.width - 2 * inset, plotH - 2 * inset), r, style = Stroke(Sticker.border.toPx()))
        if (now >= day.start && now < day.end) {
            drawRoundRect(AppColors.ink, Offset(x(now) - 1.5.dp.toPx(), 0f), Size(3.dp.toPx(), plotH), CornerRadius(1.5.dp.toPx()))
        }
        // Beschriftung alle 2 bzw. 3 Stunden zur vollen Stunde
        val every = if (length > 10 * 3600) 3 else 2
        val startDay = Instant.ofEpochSecond(day.start.toLong()).atZone(SunService.ZONE).toLocalDate()
        for (hour in 0 until 24 step every) {
            val t = startDay.atTime(hour, 0).atZone(SunService.ZONE).toEpochSecond().toDouble()
            val px = x(t)
            if (px <= 14.dp.toPx() || px >= size.width - 14.dp.toPx()) continue
            drawContext.canvas.nativeCanvas.drawText("$hour", px, size.height - 4.dp.toPx(), labelPaint)
        }
    }
}

