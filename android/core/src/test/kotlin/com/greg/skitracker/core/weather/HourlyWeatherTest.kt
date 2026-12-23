package com.greg.skitracker.core.weather

import java.time.OffsetDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class HourlyWeatherTest {
    private fun t(s: String) = OffsetDateTime.parse(s).toEpochSecond().toDouble()

    @Test fun hourlyWeatherIsReadAndSummarised() {
        val place = """{"elevation":2800,"utc_offset_seconds":3600,"current":{"time":"2026-12-23T10:00","temperature_2m":-6,"weather_code":3,"wind_speed_10m":20,"wind_gusts_10m":40},"daily":{"time":[],"weather_code":[],"temperature_2m_max":[],"temperature_2m_min":[],"snowfall_sum":[],"sunshine_duration":[],"wind_gusts_10m_max":[]},"hourly":{"time":["2026-12-23T09:00","2026-12-23T10:00","2026-12-23T11:00","2026-12-23T12:00"],"temperature_2m":[-7,-6,-5,null],"weather_code":[3,3,73,73],"wind_gusts_10m":[30,40,72,50],"snowfall":[0,0,1.4,2],"visibility":[20000,8000,300,300],"freezing_level_height":[900,1000,1100,1100]}}"""
        val w = OpenMeteo.parse("[$place,$place]", 0.0)
        val now = t("2026-12-23T10:20:00+01:00")
        val hours = w.summit.nextHours(now)
        assertEquals(2, hours.size)
        assertEquals(300.0, hours.last().visibility); assertEquals(1.4, hours.last().snowfall)
        assertEquals(3, w.summit.nextHours(t("2026-12-22T22:30:00+01:00")).size)
        assertTrue(w.summit.nextHours(now + 9 * 3600).isEmpty())
        assertEquals("Ab 11:00 Böen bis 72 km/h, Lifte können stehen.", MountainOutlook.hint(hours) { "11:00" })
        assertNull(MountainOutlook.hint(emptyList()) { "" })
    }
}
