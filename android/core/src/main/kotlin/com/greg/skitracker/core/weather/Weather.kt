package com.greg.skitracker.core.weather

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.util.Locale
import kotlin.math.roundToInt

/** Wetter für Tal und Berg (Open-Meteo). Wird gespeichert, damit es ohne Netz sichtbar bleibt. */
@Serializable
data class ResortWeather(val fetched: Time, val valley: Place, val summit: Place) {
    /**
     * Temperatur laut Vorhersage zu dieser Zeit, zwischen Tal und Berg auf die eigene Höhe umgerechnet (ohne Höhe: Berg), °C.
     * Geht ohne Netz, solange die gespeicherte Vorhersage reicht (3 Tage); danach null statt eines alten Werts.
     */
    fun temperature(time: Time, altitude: Double?): Double? {
        val top = summit.temperature(time) ?: return null
        val bottom = valley.temperature(time)
        val height = summit.elevation - valley.elevation
        if (altitude == null || bottom == null || height <= 0) return top
        return bottom + (top - bottom) * ((altitude - valley.elevation) / height).coerceIn(0.0, 1.0)
    }

    @Serializable
    data class Place(
        val name: String, val elevation: Double, val current: Current, val days: List<Day>,
        /** Stundenwerte; fehlt in älteren Zwischenspeichern. */
        val hours: List<Hour> = emptyList(),
    ) {
        /** Die nächsten Skistunden ab jetzt (die laufende zählt mit), nur von einem Tag: abends und nachts der nächste. */
        fun nextHours(now: Time, count: Int = 10, zone: java.time.ZoneId = java.time.ZoneId.of("Europe/Vienna")): List<Hour> {
            fun local(t: Time) = java.time.Instant.ofEpochSecond(t.toLong()).atZone(zone)
            val ahead = hours.filter { it.time > now - 3600 && local(it.time).hour in SKI_HOURS }
            val first = ahead.firstOrNull() ?: return emptyList()
            val day = local(first.time).toLocalDate()
            return ahead.filter { local(it.time).toLocalDate() == day }.take(count)
        }

        /** Tage ab heute: Ohne Netz ist die gespeicherte Vorhersage älter, und vergangene Tage interessieren nicht mehr. */
        fun upcomingDays(now: Time): List<Day> = days.filter { it.date > now - 86_400 }

        /** Zwischen den Stundenwerten geradlinig; null außerhalb der Vorhersage. */
        internal fun temperature(time: Time): Double? {
            val next = hours.indexOfFirst { it.time >= time }
            if (next < 0) return null
            val b = hours[next]
            if (b.time == time) return b.temperature
            val a = hours.getOrNull(next - 1) ?: return null
            return a.temperature + (b.temperature - a.temperature) * (time - a.time) / (b.time - a.time)
        }

        companion object {
            /** Stunden, in denen man Ski fährt (Ortszeit). */
            val SKI_HOURS = 8..17
        }
    }

    @Serializable
    data class Hour(
        val time: Time,
        val temperature: Double,
        val code: Int,
        /** km/h */
        val gusts: Double,
        /** cm in dieser Stunde */
        val snowfall: Double,
        /** m */
        val visibility: Double? = null,
        /** m über Meer */
        val freezingLevel: Double? = null,
    )

    @Serializable
    data class Current(
        val time: Time,
        val temperature: Double,
        val code: Int,
        /** km/h */
        val wind: Double,
        val gusts: Double,
    )

    @Serializable
    data class Day(
        val date: Time,
        val code: Int,
        val maxTemperature: Double,
        val minTemperature: Double,
        /** cm Neuschnee */
        val snowfall: Double,
        /** Stunden Sonne */
        val sunshine: Double,
        /** km/h */
        val maxGusts: Double,
    )
}

/** Wo das Wetter abgefragt wird: tiefste Talstation und höchste Bergstation. */
data class WeatherPoints(
    val valley: GeoPoint,
    val valleyElevation: Double,
    val summit: GeoPoint,
    val summitElevation: Double,
) {
    companion object {
        fun of(resort: Resort): WeatherPoints? {
            val bases = resort.lifts.mapNotNull { l -> l.bottomElevation?.let { e -> l.line.firstOrNull()?.let { it to e } } }
            val tops = resort.lifts.mapNotNull { l -> l.topElevation?.let { e -> l.line.lastOrNull()?.let { it to e } } }
            val low = bases.minByOrNull { it.second } ?: return null
            val high = tops.maxByOrNull { it.second } ?: return null
            return WeatherPoints(low.first, low.second, high.first, high.second)
        }
    }
}

/** Abfrage und Antwort von Open-Meteo (zwei Orte in einer Abfrage → JSON-Array). */
object OpenMeteo {
    /** Ausführlich in den Einstellungen unter „Quellen und Lizenzen“, an der Karte nur der Name. */
    const val SHORT_ATTRIBUTION = "Open-Meteo.com"
    const val ATTRIBUTION = "Wetterdaten: Open-Meteo.com (CC BY 4.0)"

    /** So viele Tage zeigt die Karte. */
    const val FORECAST_DAYS = 10
    /** Stundenwerte nur für die ersten Tage: Danach sind sie geraten, und niemand soll sie für bare Münze nehmen. */
    const val HOURLY_DAYS = 3
    /** Ab diesem Tag (0 = heute) ist die Vorhersage nur noch ein grober Trend. */
    const val TREND_FROM = 5

    fun url(p: WeatherPoints, timeZone: String = "Europe/Vienna"): String {
        fun f(v: Double, d: Int = 4) = String.format(Locale.US, "%.${d}f", v)
        val q = listOf(
            "latitude" to "${f(p.valley.latitude)},${f(p.summit.latitude)}",
            "longitude" to "${f(p.valley.longitude)},${f(p.summit.longitude)}",
            "elevation" to "${f(p.valleyElevation, 0)},${f(p.summitElevation, 0)}",
            "current" to "temperature_2m,weather_code,wind_speed_10m,wind_gusts_10m",
            "hourly" to "temperature_2m,weather_code,wind_gusts_10m,snowfall,visibility,freezing_level_height",
            "daily" to "weather_code,temperature_2m_max,temperature_2m_min,snowfall_sum,sunshine_duration,wind_gusts_10m_max",
            "forecast_days" to "$FORECAST_DAYS",
            "timezone" to timeZone,
        )
        return "https://api.open-meteo.com/v1/forecast?" +
            q.joinToString("&") { (k, v) -> "$k=" + java.net.URLEncoder.encode(v, "UTF-8").replace("%2C", ",") }
    }

    fun parse(text: String, fetched: Time): ResortWeather {
        val raws = Json.parseToJsonElement(text).jsonArray
        require(raws.size == 2) { "2 Orte erwartet" }
        fun place(r: JsonObject, name: String): ResortWeather.Place {
            val offset = ZoneOffset.ofTotalSeconds(r["utc_offset_seconds"]!!.jsonPrimitive.intOrNull ?: 0)
            val d = r["daily"]!!.jsonObject
            fun dl(k: String) = d[k]!!.jsonArray
            val times = dl("time").map { it.jsonPrimitive.content }
            val days = times.indices.map { i ->
                fun v(k: String) = (dl(k)[i] as? JsonPrimitive)?.doubleOrNull ?: 0.0
                ResortWeather.Day(
                    date = LocalDate.parse(times[i]).atStartOfDay().toEpochSecond(offset).toDouble(),
                    code = (dl("weather_code")[i] as? JsonPrimitive)?.intOrNull ?: 0,
                    maxTemperature = v("temperature_2m_max"), minTemperature = v("temperature_2m_min"),
                    snowfall = v("snowfall_sum"), sunshine = v("sunshine_duration") / 3600,
                    maxGusts = v("wind_gusts_10m_max"),
                )
            }
            val c = r["current"]!!.jsonObject
            fun cv(k: String) = c[k]!!.jsonPrimitive.doubleOrNull ?: 0.0
            val time = runCatching {
                LocalDateTime.parse(c["time"]!!.jsonPrimitive.content).toEpochSecond(offset).toDouble()
            }.getOrDefault(fetched)
            val hours = (r["hourly"] as? JsonObject)?.let { h ->
                fun list(k: String) = h[k] as? kotlinx.serialization.json.JsonArray
                fun value(k: String, i: Int) = list(k)?.getOrNull(i)?.let { (it as? JsonPrimitive)?.doubleOrNull }
                val ht = list("time") ?: return@let emptyList()
                ht.indices.take(HOURLY_DAYS * 24).mapNotNull { i ->
                    val t = runCatching { LocalDateTime.parse(ht[i].jsonPrimitive.content).toEpochSecond(offset).toDouble() }.getOrNull() ?: return@mapNotNull null
                    val temp = value("temperature_2m", i) ?: return@mapNotNull null
                    ResortWeather.Hour(
                        t, temp, value("weather_code", i)?.toInt() ?: 0, value("wind_gusts_10m", i) ?: 0.0,
                        value("snowfall", i) ?: 0.0, value("visibility", i), value("freezing_level_height", i),
                    )
                }
            } ?: emptyList()
            return ResortWeather.Place(
                name, r["elevation"]!!.jsonPrimitive.doubleOrNull ?: 0.0,
                ResortWeather.Current(time, cv("temperature_2m"), c["weather_code"]!!.jsonPrimitive.intOrNull ?: 0,
                    cv("wind_speed_10m"), cv("wind_gusts_10m")),
                days, hours,
            )
        }
        return ResortWeather(fetched, place(raws[0].jsonObject, "Tal"), place(raws[1].jsonObject, "Berg"))
    }
}

/** WMO-Wettercode → Text, neutraler Symbolname und Hinweis. */
object WeatherCode {
    fun title(code: Int): String = when (code) {
        0 -> "Sonnig"
        1 -> "Überwiegend sonnig"
        2 -> "Teilweise bewölkt"
        3 -> "Bedeckt"
        45, 48 -> "Nebel"
        51, 53, 55, 56, 57 -> "Nieselregen"
        61, 63, 65, 66, 67, 80, 81, 82 -> "Regen"
        71, 73, 75, 77, 85, 86 -> "Schneefall"
        95, 96, 99 -> "Gewitter"
        else -> "Unbekannt"
    }

    enum class Symbol { SUN, MOSTLY_SUN, PARTLY_CLOUDY, CLOUDY, FOG, DRIZZLE, RAIN, SNOW, THUNDER, UNKNOWN }

    fun symbol(code: Int): Symbol = when (code) {
        0 -> Symbol.SUN
        1 -> Symbol.MOSTLY_SUN
        2 -> Symbol.PARTLY_CLOUDY
        3 -> Symbol.CLOUDY
        45, 48 -> Symbol.FOG
        51, 53, 55, 56, 57 -> Symbol.DRIZZLE
        61, 63, 65, 66, 67, 80, 81, 82 -> Symbol.RAIN
        71, 73, 75, 77, 85, 86 -> Symbol.SNOW
        95, 96, 99 -> Symbol.THUNDER
        else -> Symbol.UNKNOWN
    }

    /** Hinweis für Skifahrer (Sturm, Nebel, Neuschnee). */
    fun hint(day: ResortWeather.Day): String? = when {
        day.maxGusts >= 70 -> "Sturm am Berg: Lifte können stehen."
        day.snowfall >= 10 -> "Neuschnee: ${day.snowfall.roundToInt()} cm."
        day.code in listOf(45, 48) -> "Nebel: schlechte Sicht."
        else -> null
    }
}


/** Was das Wetter fürs Skifahren heißt, in einem Satz (nur wenn es etwas zu sagen gibt; wie iOS). */
object MountainOutlook {
    /** Unter dieser Sichtweite sieht man die nächste Pistenmarkierung kaum, m. */
    const val POOR_VISIBILITY = 500.0
    /** Ab diesen Böen stellen Seilbahnen oft auf langsam oder zu, km/h. */
    const val STRONG_GUSTS = 60.0

    fun hint(hours: List<ResortWeather.Hour>, format: (Time) -> String): String? {
        hours.firstOrNull { it.gusts >= STRONG_GUSTS }?.let { h ->
            return "Ab ${format(h.time)} Böen bis ${Math.round(hours.maxOf { it.gusts })} km/h, Lifte können stehen."
        }
        hours.firstOrNull { (it.visibility ?: Double.POSITIVE_INFINITY) < POOR_VISIBILITY }?.let { h ->
            return "Ab ${format(h.time)} schlechte Sicht am Berg (unter ${POOR_VISIBILITY.toInt()} m)."
        }
        val snow = hours.sumOf { it.snowfall }
        if (snow >= 3) return "${Math.round(snow)} cm Neuschnee bis zum Abend."
        return null
    }
}
