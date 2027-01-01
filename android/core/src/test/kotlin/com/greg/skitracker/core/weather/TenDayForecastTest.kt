package com.greg.skitracker.core.weather

import com.greg.skitracker.core.domain.GeoPoint
import java.time.LocalDate
import java.time.OffsetDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class TenDayForecastTest {
    private fun t(s: String) = OffsetDateTime.parse(s).toEpochSecond().toDouble()
    private val first = LocalDate.parse("2027-01-02")

    private fun place(): String {
        val days = (0L until 10).map { first.plusDays(it) }
        val hours = days.flatMap { d -> (0..23).map { "\"${d}T%02d:00\"".format(it) } }
        fun list(n: Int, v: String) = List(n) { v }.joinToString(",", "[", "]")
        return """{"elevation":2800,"utc_offset_seconds":3600,
            "current":{"time":"2027-01-02T10:00","temperature_2m":-6,"weather_code":3,"wind_speed_10m":20,"wind_gusts_10m":40},
            "daily":{"time":${days.map { "\"$it\"" }},"weather_code":${list(10, "3")},"temperature_2m_max":${list(10, "1")},"temperature_2m_min":${list(10, "-5")},
              "snowfall_sum":${list(10, "0")},"sunshine_duration":${list(10, "7200")},"wind_gusts_10m_max":${list(10, "20")}},
            "hourly":{"time":$hours,"temperature_2m":${list(240, "-4")},"weather_code":${list(240, "3")},"wind_gusts_10m":${list(240, "20")},"snowfall":${list(240, "0")}}}"""
    }

    @Test fun keepsTenDaysButOnlyThreeDaysOfHours() {
        val w = OpenMeteo.parse("[${place()},${place()}]", 0.0)
        assertEquals(10, w.summit.days.size)
        assertEquals(72, w.summit.hours.size)
        assertEquals(10, w.summit.upcomingDays(t("2027-01-02T23:30:00+01:00")).size)
        assertEquals(8, w.summit.upcomingDays(t("2027-01-04T00:30:00+01:00")).size)
        assertTrue(w.summit.upcomingDays(t("2027-01-20T12:00:00+01:00")).isEmpty())
    }

    @Test fun asksForTenDays() {
        val p = GeoPoint(47.0, 10.3)
        assertTrue("forecast_days=10" in OpenMeteo.url(WeatherPoints(p, 1400.0, p, 2800.0)))
    }
}
