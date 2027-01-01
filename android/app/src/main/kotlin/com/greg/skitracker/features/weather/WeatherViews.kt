package com.greg.skitracker.features.weather

import androidx.compose.material.icons.filled.Air
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.Thunderstorm
import androidx.compose.material.icons.filled.Umbrella
import androidx.compose.material.icons.filled.WbCloudy
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Water
import androidx.compose.material.icons.filled.Help
import androidx.compose.material.icons.filled.FilterDrama
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.greg.skitracker.app.container
import com.greg.skitracker.core.weather.OpenMeteo
import com.greg.skitracker.core.weather.MountainOutlook
import com.greg.skitracker.core.weather.ResortWeather
import com.greg.skitracker.core.weather.WeatherCode
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Banner
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.SectionTitle
import com.greg.skitracker.designsystem.Spacing
import java.time.Instant
import java.time.ZoneId
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.roundToInt

fun WeatherCode.Symbol.icon(): ImageVector = when (this) {
    WeatherCode.Symbol.SUN -> Icons.Filled.WbSunny
    WeatherCode.Symbol.MOSTLY_SUN -> Icons.Filled.WbSunny
    WeatherCode.Symbol.PARTLY_CLOUDY -> Icons.Filled.FilterDrama
    WeatherCode.Symbol.CLOUDY -> Icons.Filled.Cloud
    WeatherCode.Symbol.FOG -> Icons.Filled.WbCloudy
    WeatherCode.Symbol.DRIZZLE -> Icons.Filled.Water
    WeatherCode.Symbol.RAIN -> Icons.Filled.Umbrella
    WeatherCode.Symbol.SNOW -> Icons.Filled.AcUnit
    WeatherCode.Symbol.THUNDER -> Icons.Filled.Thunderstorm
    WeatherCode.Symbol.UNKNOWN -> Icons.Filled.Help
}

fun WeatherCode.Symbol.tint(): Color = when (this) {
    WeatherCode.Symbol.SUN, WeatherCode.Symbol.MOSTLY_SUN -> AppColors.sun
    WeatherCode.Symbol.SNOW -> AppColors.cobalt
    WeatherCode.Symbol.RAIN, WeatherCode.Symbol.DRIZZLE -> AppColors.cobalt
    WeatherCode.Symbol.THUNDER -> AppColors.cobalt
    else -> AppColors.queue
}

/** Wetter kurz auf der Tafel von „Heute“: Tal und Berg nebeneinander. */
@Composable
fun WeatherStrip() {
    val c = LocalContext.current.container
    val weather by c.weather.weather.collectAsState()
    val error by c.weather.error.collectAsState()
    LaunchedEffect(Unit) { c.weather.refresh() }
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(Radius.m)).background(AppColors.gradient(AppColors.surface)).padding(Spacing.m)) {
        val w = weather
        when {
            w != null -> Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m), verticalAlignment = Alignment.CenterVertically) {
                StripPlace(w.valley, Modifier.weight(1f))
                Box(Modifier.width(1.dp).height(40.dp).background(AppColors.snowShade))
                StripPlace(w.summit, Modifier.weight(1f))
            }
            error != null -> Text(error ?: "", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
            else -> Text("Wetter wird geladen …", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
        }
    }
}

@Composable
private fun StripPlace(p: ResortWeather.Place, modifier: Modifier) {
    val symbol = WeatherCode.symbol(p.current.code)
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(Spacing.s), verticalAlignment = Alignment.CenterVertically) {
        Icon(symbol.icon(), null, Modifier.size(26.dp), tint = symbol.tint())
        Column {
            Text("${p.current.temperature.roundToInt()}° · ${p.name}", fontWeight = FontWeight.Medium, color = AppColors.textPrimary, maxLines = 1)
            Text(
                "${WeatherCode.title(p.current.code)} · Wind ${p.current.wind.roundToInt()} km/h",
                style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary, maxLines = 1,
            )
        }
    }
}

/** Wetter ausführlich: jetzt im Tal und am Berg, dazu zehn Tage am Berg zum Wischen. */
@Composable
fun WeatherCard() {
    val c = LocalContext.current.container
    val weather by c.weather.weather.collectAsState()
    val error by c.weather.error.collectAsState()
    LaunchedEffect(Unit) { c.weather.refresh() }
    AppCard(radius = Radius.xl) {
        SectionTitle("Wetter")
        val w = weather
        if (w == null) {
            Text(error ?: "Wird geladen …", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
            return@AppCard
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.m)) {
            NowPlace(w.valley, Modifier.weight(1f))
            NowPlace(w.summit, Modifier.weight(1f))
        }
        val hours = w.summit.nextHours(System.currentTimeMillis() / 1000.0)
        val outlook = MountainOutlook.hint(hours) { t -> Format.time(t) }
        if (outlook != null) Banner(outlook, icon = Icons.Filled.Warning)
        if (hours.size > 2) {   // am Abend bliebe eine einzelne Stunde übrig
            val first = hours.first()
            val today = Instant.ofEpochSecond(first.time.toLong()).atZone(ZoneId.systemDefault()).toLocalDate() == java.time.LocalDate.now()
            Text(if (today) "Stunden am Berg" else "Morgen am Berg", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
            HourStrip(hours)
            val sight = hours.mapNotNull { it.visibility }.minOrNull()
            val freezing = first.freezingLevel
            val snow = hours.sumOf { it.snowfall }
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.l)) {
                sight?.let { Fact(if (it >= 1000) "${Format.decimal(it / 1000, 0)} km" else "${it.roundToInt()} m", "Sicht", Modifier.weight(1f)) }
                freezing?.let { Fact(Format.altitude(it), "Nullgradgrenze", Modifier.weight(1f)) }
                Fact("${Format.decimal(snow, if (snow < 10) 1 else 0)} cm", "Neuschnee", Modifier.weight(1f))
            }
        }
        val days = w.summit.upcomingDays(System.currentTimeMillis() / 1000.0)
        if (days.isNotEmpty()) {
            Text("Nächste Tage am Berg", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
            androidx.compose.foundation.lazy.LazyRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
                items(days.size) { i -> DayTile(days[i], isTrend = days[i].date >= w.fetched + (OpenMeteo.TREND_FROM - 1) * 86_400.0) }
            }
            Text("Zum Wischen. Blasse Tage sind nur ein grober Trend.", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
        }
        if (outlook == null) days.firstOrNull()?.let { WeatherCode.hint(it) }?.let { Banner(it, icon = Icons.Filled.Warning) }
        Text("Stand ${Format.time(w.fetched)} · ${OpenMeteo.SHORT_ATTRIBUTION}", style = MaterialTheme.typography.labelSmall, color = AppColors.textTertiary)
    }
}

@Composable
private fun NowPlace(p: ResortWeather.Place, modifier: Modifier) {
    val symbol = WeatherCode.symbol(p.current.code)
    Column(modifier, verticalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
        Text("${p.name} · ${Format.altitude(p.elevation)}", style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
            Icon(symbol.icon(), null, Modifier.size(30.dp), tint = symbol.tint())
            Text("${p.current.temperature.roundToInt()}°", style = MaterialTheme.typography.headlineMedium, color = AppColors.textPrimary)
        }
        Text(WeatherCode.title(p.current.code), style = MaterialTheme.typography.bodySmall, color = AppColors.textPrimary)
        Text("Wind ${p.current.wind.roundToInt()} km/h, Böen ${p.current.gusts.roundToInt()}", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary)
    }
}

@Composable
private fun DayTile(d: ResortWeather.Day, isTrend: Boolean) {
    val symbol = WeatherCode.symbol(d.code)
    val date = Instant.ofEpochMilli((d.date * 1000).toLong()).atZone(ZoneId.of("Europe/Vienna")).toLocalDate()
    val name = if (date == java.time.LocalDate.now()) "Heute" else "${date.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.GERMANY)} ${date.dayOfMonth}."
    Column(
        Modifier.widthIn(min = 76.dp).alpha(if (isTrend) 0.6f else 1f).clip(RoundedCornerShape(Radius.s)).background(AppColors.field).padding(Spacing.s),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Spacing.xxs),
    ) {
        Text(name, style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
        Icon(symbol.icon(), null, Modifier.size(22.dp), tint = symbol.tint())
        Text("${d.maxTemperature.roundToInt()}° / ${d.minTemperature.roundToInt()}°", style = MaterialTheme.typography.bodySmall, color = AppColors.textPrimary)
        // Neuschnee, sonst Sonnenstunden
        val snows = d.snowfall >= 0.5
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Spacing.xxs)) {
            Icon(if (snows) Icons.Filled.AcUnit else Icons.Filled.WbSunny, if (snows) "Neuschnee" else "Sonne", Modifier.size(12.dp), tint = AppColors.textSecondary)
            Text(if (snows) "${d.snowfall.roundToInt()} cm" else "${d.sunshine.roundToInt()} h", style = MaterialTheme.typography.labelSmall, color = AppColors.textSecondary)
        }
    }
}

/** Stunden am Berg nebeneinander: Uhrzeit, Symbol, Temperatur, Böen. */
@Composable
private fun HourStrip(hours: List<ResortWeather.Hour>) {
    androidx.compose.foundation.lazy.LazyRow(horizontalArrangement = Arrangement.spacedBy(Spacing.s)) {
        items(hours.size) { i ->
            val h = hours[i]
            val symbol = WeatherCode.symbol(h.code)
            Column(
                Modifier.clip(RoundedCornerShape(Radius.s)).background(AppColors.field).padding(horizontal = Spacing.s, vertical = Spacing.xs),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.xxs),
            ) {
                Text(Format.time(h.time).substringBefore(':'), style = MaterialTheme.typography.labelMedium, color = AppColors.textSecondary)
                Icon(symbol.icon(), null, Modifier.size(20.dp), tint = symbol.tint())
                Text("${h.temperature.roundToInt()}°", style = MaterialTheme.typography.bodySmall, color = AppColors.textPrimary)
                val gustColor = if (h.gusts >= MountainOutlook.STRONG_GUSTS) AppColors.danger else AppColors.textTertiary
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Air, "Böen", Modifier.size(12.dp), tint = gustColor)
                    Text("${h.gusts.roundToInt()}", style = MaterialTheme.typography.labelSmall, color = gustColor)
                }
            }
        }
    }
}

@Composable
private fun Fact(value: String, title: String, modifier: Modifier) {
    Column(modifier) {
        Text(value, style = MaterialTheme.typography.titleSmall, color = AppColors.textPrimary)
        Text(title, style = MaterialTheme.typography.labelSmall, color = AppColors.textSecondary)
    }
}
