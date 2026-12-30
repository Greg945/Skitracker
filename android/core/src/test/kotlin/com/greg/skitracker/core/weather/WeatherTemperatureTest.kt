package com.greg.skitracker.core.weather

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class WeatherTemperatureTest {
    private fun place(elevation: Double, vararg t: Double) = ResortWeather.Place(
        "", elevation, ResortWeather.Current(0.0, 99.0, 0, 0.0, 0.0), emptyList(),
        t.mapIndexed { i, v -> ResortWeather.Hour(i * 3600.0, v, 0, 0.0, 0.0) },
    )
    private val weather = ResortWeather(0.0, place(1_400.0, 2.0, 4.0), place(2_800.0, -10.0, -8.0))

    private fun check(expected: Double, time: Double, altitude: Double?) = assertEquals(expected, assertNotNull(weather.temperature(time, altitude)), 1e-9)

    @Test
    fun followsTimeAndAltitude() {
        check(2.0, 0.0, 1_400.0)
        check(-9.0, 1_800.0, 2_800.0)
        check(-3.0, 1_800.0, 2_100.0)
        check(4.0, 3_600.0, 1_000.0)    // unter dem Tal nicht weiterrechnen
        check(-10.0, 0.0, null)
    }

    @Test
    fun hasNoValueOutsideTheForecast() {
        assertNull(weather.temperature(3_601.0, 2_000.0))
        assertNull(weather.temperature(-1.0, 2_000.0))
        assertNull(ResortWeather(0.0, place(1_400.0), place(2_800.0)).temperature(0.0, 2_000.0))
    }
}
