package com.greg.skitracker.core.power

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BatteryOutlookTest {
    /** Wie iOS 4.35: heute und Erfahrung gemischt. */
    @Test
    fun batteryOutlookBlendsTodayWithExperience() {
        val zone = java.time.ZoneId.of("Europe/Vienna")
        val noon = java.time.ZonedDateTime.of(2027, 1, 5, 12, 0, 0, 0, zone).toEpochSecond().toDouble()
        fun make(level: Double, used: Double, hours: Double, learned: BatteryStats.Entry? = null) =
            BatteryOutlook.make(level, used, hours, learned, noon, zone)
        // Ohne Erfahrung erst nach 1 h und 3 %
        assertNull(make(0.8, 5.0, 0.5))
        assertNull(make(0.8, 0.0, 3.0))
        val today = assertNotNull(make(0.7, 20.0, 2.0))   // 10 %/h, 60 % bis zur Reserve
        assertTrue(abs(today.perHour - 10) < 1e-9 && !today.isTooShort)
        assertEquals(noon + 6 * 3600, today.lastsUntil)
        assertTrue(assertNotNull(make(0.4, 20.0, 2.0)).isTooShort)   // bis 15 Uhr
        // Erfahrung zählt höchstens 2 h: (10 + 2 · 5) / (1 + 2)
        val blended = assertNotNull(make(0.7, 10.0, 1.0, BatteryStats.Entry(hours = 30.0, percent = 150.0)))
        assertTrue(abs(blended.perHour - 20.0 / 3) < 1e-9)
        // Gleich nach dem Start keine Warnung
        assertFalse(assertNotNull(make(0.2, 0.0, 0.1, BatteryStats.Entry(hours = 30.0, percent = 300.0))).isTooShort)
    }
}
