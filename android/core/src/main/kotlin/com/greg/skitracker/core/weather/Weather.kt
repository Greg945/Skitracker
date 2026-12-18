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
    @Serializable
    data class Place(val name: String, val elevation: Double, val current: Current, val days: List<Day>)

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
    const val ATTRIBUTION = "Wetterdaten: Open-Meteo.com (CC BY 4.0)"

    fun url(p: WeatherPoints, timeZone: String = "Europe/Vienna"): String {
        fun f(v: Double, d: Int = 4) = String.format(Locale.US, "%.${d}f", v)
        val q = listOf(
            "latitude" to "${f(p.valley.latitude)},${f(p.summit.latitude)}",
            "longitude" to "${f(p.valley.longitude)},${f(p.summit.longitude)}",
            "elevation" to "${f(p.valleyElevation, 0)},${f(p.summitElevation, 0)}",
            "current" to "temperature_2m,weather_code,wind_speed_10m,wind_gusts_10m",
            "daily" to "weather_code,temperature_2m_max,temperature_2m_min,snowfall_sum,sunshine_duration,wind_gusts_10m_max",
            "forecast_days" to "3",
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
            return ResortWeather.Place(
                name, r["elevation"]!!.jsonPrimitive.doubleOrNull ?: 0.0,
                ResortWeather.Current(time, cv("temperature_2m"), c["weather_code"]!!.jsonPrimitive.intOrNull ?: 0,
                    cv("wind_speed_10m"), cv("wind_gusts_10m")),
                days,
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

