package com.greg.skitracker.features.history

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.Luggage
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import com.greg.skitracker.app.Screen
import com.greg.skitracker.app.container
import com.greg.skitracker.app.navigator
import com.greg.skitracker.core.analysis.DayInput
import com.greg.skitracker.core.analysis.SkiTrip
import com.greg.skitracker.core.analysis.TripSummary
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.TrackingMode
import com.greg.skitracker.core.store.DayRecord
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.AppText
import com.greg.skitracker.designsystem.BigNumber
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.GroupPicker
import com.greg.skitracker.designsystem.PageScroll
import com.greg.skitracker.designsystem.PisteDot
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.ScreenHeader
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.designsystem.StatTile
import com.greg.skitracker.designsystem.StickerChip
import com.greg.skitracker.designsystem.TileGrid
import com.greg.skitracker.designsystem.color
import com.greg.skitracker.designsystem.pressable
import com.greg.skitracker.designsystem.title
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale

private val deAT = Locale.forLanguageTag("de-AT")
private fun zoned(t: Double) = Instant.ofEpochMilli((t * 1000).toLong()).atZone(ZoneId.systemDefault())
private fun weekdayShort(t: Double) = zoned(t).dayOfWeek.getDisplayName(TextStyle.SHORT, deAT).trimEnd('.')
private fun longDate(t: Double) = DateTimeFormatter.ofPattern("EEEE, d. MMMM", deAT).format(zoned(t))

/** „21.–27. Dezember“ bzw. „29. Dezember – 3. Jänner“ */
val SkiTrip.title: String
    get() {
        val f = DateTimeFormatter.ofPattern("d. MMMM", deAT)
        val s = zoned(start); val e = zoned(end)
        return if (s.year == e.year && s.month == e.month) "${s.dayOfMonth}.–${f.format(e)}" else "${f.format(s)} – ${f.format(e)}"
    }

/** Urlaube aus den Skitagen; Tage im Testmodus zählen nicht. */
fun skiTrips(days: List<DayRecord>): List<SkiTrip> = SkiTrip.all(days.filter { it.mode == TrackingMode.SKI }.map { it.id to it.startDate })

private enum class TripMetric(val title: String) {
    DESCENT("Bergab"), RUNS("Abfahrten"), SPEED("Spitze"), SKIING("Fahrzeit");

    fun value(d: TripSummary.Day): Double = when (this) {
        DESCENT -> d.descent; RUNS -> d.runs.toDouble(); SPEED -> d.topSpeed * 3.6; SKIING -> d.skiing / 60
    }
    fun text(d: TripSummary.Day): String = when (this) {
        DESCENT -> Format.altitude(d.descent); RUNS -> Format.runs(d.runs); SPEED -> Format.speed(d.topSpeed); SKIING -> Format.hoursMinutes(d.skiing)
    }
}

/** Ein Skiurlaub (wie `TripView.swift`): Summen, Tage im Vergleich, Pisten, Zeit und die besten Momente. */
@Composable
fun TripScreen(tripID: String) {
    val context = LocalContext.current
    val c = context.container
    val nav = navigator
    val all by c.store.days.collectAsState()
    val finished = all.filter { !it.isActive }
    val trip = skiTrips(finished).firstOrNull { it.id == tripID }
    val summary by produceState<TripSummary?>(null, trip) {
        val t = trip ?: return@produceState
        value = withContext(Dispatchers.Default) {
            val ids = t.dayIDs.toSet()
            val days = finished.filter { it.id in ids }
            val known = finished.filter { it.mode == TrackingMode.SKI && it.startDate < t.start }
                .flatMap { DaySummary(c.store.segments(it)).pisteCounts.keys }.toSet()
            TripSummary(days.map { DayInput(it.id, it.startDate, c.store.segments(it), it.maxAltitude, it.descent) },
                days.associate { it.id to it.distance }, days.associate { it.id to it.maxSpeed }, known)
        }
    }
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(trip?.title ?: "Urlaub", onBack = { nav.pop() }) {
            val s = summary
            if (trip != null && s != null) IconButton({ shareTrip(context, trip, s, c.defaultResort?.manifest?.name) }) {
                Icon(Icons.Filled.Share, "Teilen", tint = AppColors.textPrimary)
            }
        }
        val s = summary
        if (trip == null || s == null) {
            Box(Modifier.fillMaxWidth().height(240.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = AppColors.accent) }
            return@Column
        }
        PageScroll {
            Header(trip, s)
            Comparison(s)
            Pistes(s)
            TimeShares(s)
            if (s.records.orderedEntries.isNotEmpty()) {
                SectionTitle("Das Beste")
                for (entry in s.records.orderedEntries) RecordTicket(entry) { nav.push(Screen.DayDetail(entry.dayID)) }
            }
        }
    }
}

@Composable
private fun Header(trip: SkiTrip, s: TripSummary) {
    val rest = trip.calendarDays() - s.days.map { SkiTrip.date(it.date, ZoneId.systemDefault()) }.toSet().size
    AppCard {
        Column {
            BigNumber(formatted = Format.altitude(s.descent), style = AppText.hero)
            Text("bergab an ${s.days.size} Skitagen" + if (rest > 0) ", $rest ohne Ski" else "", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
        }
        TileGrid(3, listOf(
            { m -> StatTile("Abfahrten", "${s.runs}", m) },
            { m -> StatTile("Strecke", Format.distance(s.distance), m) },
            { m -> StatTile("Lifte", "${s.lifts}", m) },
        ))
    }
}

@Composable
private fun Comparison(s: TripSummary) {
    val nav = navigator
    var metric by rememberSaveable { mutableStateOf(TripMetric.DESCENT) }
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    val day = s.days.firstOrNull { it.id == selected } ?: s.days.maxByOrNull { metric.value(it) }
    AppCard {
        Text("Tage im Vergleich", style = AppText.title, color = AppColors.textPrimary)
        GroupPicker(metric, TripMetric.entries.map { it to it.title }, { metric = it })
        val top = maxOf(s.days.maxOfOrNull { metric.value(it) } ?: 1.0, 1.0)
        Row(Modifier.fillMaxWidth().height(144.dp), horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalAlignment = Alignment.Bottom) {
            for (d in s.days) {
                Column(Modifier.weight(1f).pressable { selected = d.id }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
                    val shape = RoundedCornerShape(6.dp)
                    Box(Modifier.fillMaxWidth().height(maxOf(8.0, 120 * metric.value(d) / top).dp)
                        .background(if (d.id == day?.id) AppColors.cobalt else AppColors.cobaltSoft, shape).border(1.5.dp, AppColors.outline, shape))
                    Text(weekdayShort(d.date), fontSize = 11.sp, fontWeight = FontWeight.Bold, color = AppColors.textSecondary, maxLines = 1)
                }
            }
        }
        if (day != null) {
            Row(Modifier.fillMaxWidth().pressable { nav.push(Screen.DayDetail(day.id)) }.padding(vertical = Spacing.xs), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(longDate(day.date), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
                    Text("${Format.runs(day.runs)} · ${Format.altitude(day.descent)} · ${Format.speed(day.topSpeed)}", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary)
                }
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = AppColors.textTertiary)
            }
        }
    }
}

@Composable
private fun Pistes(s: TripSummary) {
    val resort = LocalContext.current.container.defaultResort ?: return
    if (s.pistes.isEmpty()) return
    val favourites = s.pistes.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).take(5)
    AppCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("${s.pistes.size} verschiedene Pisten", style = AppText.title, color = AppColors.textPrimary, modifier = Modifier.weight(1f))
            if (s.newPistes.isNotEmpty()) StickerChip("${s.newPistes.size} neu", Icons.Filled.Flag)
        }
        for ((key, count) in favourites) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                PisteDot(resort.pisteForGroup(key)?.difficulty?.color ?: SegmentKind.RUN.color, 14.dp)
                Text(resort.titleForGroup(key), Modifier.weight(1f), fontSize = 14.sp, color = AppColors.textPrimary, maxLines = 1)
                Text("$count×", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            }
        }
    }
}

@Composable
private fun TimeShares(s: TripSummary) {
    AppCard {
        Text("Wie die Zeit verging", style = AppText.title, color = AppColors.textPrimary)
        for (kind in SegmentKind.entries.filter { (s.time[it] ?: 0.0) >= 60 }) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                Box(Modifier.size(10.dp).background(kind.color, CircleShape))
                Text(kind.title, Modifier.weight(1f), fontSize = 14.sp, color = AppColors.textPrimary)
                Text("${(s.share(kind) * 100).toInt()} %", fontSize = 14.sp, color = AppColors.textSecondary)
                Text(Format.hoursMinutes(s.time[kind] ?: 0.0), Modifier.width(96.dp), fontSize = 14.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary,
                    textAlign = androidx.compose.ui.text.style.TextAlign.End)
            }
        }
    }
}

/** Zeile im Verlauf über den Tagen des Urlaubs. */
@Composable
fun TripRow(trip: SkiTrip, days: List<DayRecord>, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Radius.m)
    Row(
        Modifier.fillMaxWidth().background(AppColors.surface, shape).border(1.5.dp, AppColors.stroke, shape).pressable(onClick).padding(Spacing.m),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.m),
    ) {
        Box(Modifier.size(52.dp).background(AppColors.marker, RoundedCornerShape(Radius.s)).border(1.5.dp, AppColors.outline, RoundedCornerShape(Radius.s)),
            contentAlignment = Alignment.Center) { Icon(Icons.Filled.Luggage, null, tint = AppColors.ink) }
        Column(Modifier.weight(1f)) {
            Text(trip.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = AppColors.textPrimary)
            Text("${days.size} Skitage · ${Format.runs(days.sumOf { it.runCount })} · ${Format.altitude(days.sumOf { it.descent })}",
                fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppColors.textSecondary, maxLines = 1)
        }
    }
}

/** Teilen-Bild des Urlaubs, gleiche Größe wie das eines Tages (360 × 450 mal 3). */
private fun renderTrip(trip: SkiTrip, s: TripSummary, resortName: String?): Bitmap {
    val w = 360f; val h = 450f; val k = 3f
    val bmp = Bitmap.createBitmap((w * k).toInt(), (h * k).toInt(), Bitmap.Config.ARGB_8888)
    val c = Canvas(bmp); c.scale(k, k)
    c.drawColor(AppColors.cobalt.toArgb())
    fun paint(size: Float, bold: Boolean, alpha: Int = 255, color: Int = android.graphics.Color.WHITE) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size; typeface = Typeface.create(Typeface.DEFAULT, if (bold) Typeface.BOLD else Typeface.NORMAL); this.color = color; this.alpha = alpha
    }
    c.drawText(trip.title, 24f, 50f, paint(26f, true))
    c.drawText(resortName ?: "Skiurlaub", 24f, 72f, paint(14f, false, 217))
    val top = maxOf(s.days.maxOfOrNull { it.descent } ?: 1.0, 1.0)
    val n = s.days.size.coerceAtLeast(1)
    val gap = 6f; val bw = (w - 48f - gap * (n - 1)) / n
    s.days.forEachIndexed { i, d ->
        val x = 24f + i * (bw + gap)
        val bh = maxOf(6.0, 130 * d.descent / top).toFloat()
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (d.id == s.best?.id) AppColors.marker.toArgb() else android.graphics.Color.WHITE }
        c.drawRoundRect(RectF(x, 230f - bh, x + bw, 230f), 6f, 6f, fill)
        val p = paint(11f, true); val label = weekdayShort(d.date)
        c.drawText(label, x + (bw - p.measureText(label)) / 2, 246f, p)
    }
    c.drawText(Format.altitude(s.descent), 24f, 310f, paint(44f, true))
    c.drawText("bergab an ${s.days.size} Skitagen", 24f, 330f, paint(13f, false, 217))
    val values = listOf("${s.runs}" to "Abfahrten", Format.distance(s.distance) to "Strecke", Format.speed(s.topSpeed) to "Spitze", "${s.pistes.size}" to "Pisten")
    values.forEachIndexed { i, (v, l) ->
        val x = 24f + i * (w - 48f) / 4
        c.drawText(v, x, 372f, paint(17f, true)); c.drawText(l, x, 388f, paint(11f, false, 217))
    }
    c.drawText("Skitracker", 24f, 426f, paint(11f, true, 178))
    return bmp
}

private fun shareTrip(context: Context, trip: SkiTrip, s: TripSummary, resortName: String?) {
    val bmp = renderTrip(trip, s, resortName)
    val dir = File(context.cacheDir, "share").apply { mkdirs() }
    val file = File(dir, "Skiurlaub.png")
    file.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(send, trip.title))
}
