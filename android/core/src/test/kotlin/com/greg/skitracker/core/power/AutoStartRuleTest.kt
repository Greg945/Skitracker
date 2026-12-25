package com.greg.skitracker.core.power

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Wie die neuen Fälle in `PowerPolicyTests.swift` (iOS 4.15). */
class AutoStartRuleTest {
    @Test fun autoStartZonesAreLeftEveryEvening() {
        val resort = Fixtures.ischgl
        val zones = AutoStartRule.zones(resort)
        assertEquals(5, zones.count { ".valley." in it.id })
        assertEquals(2, zones.count { ".hub." in it.id })
        assertTrue(zones.size <= 20)
        val village = GeoPoint(47.0125, 10.2925)
        assertFalse(zones.any { ".hub." in it.id && it.contains(village) })
        val idalp = resort.liftForGroup("lift:B1")!!.line.first()
        assertTrue(zones.any { it.contains(idalp) })
    }

    @Test fun autoStartTriggersOncePerDayInTheMorning() {
        val zone = ZoneId.of("Europe/Vienna")
        fun at(day: Int, hour: Int) = ZonedDateTime.of(2027, 1, day, hour, 0, 0, 0, zone).toEpochSecond().toDouble()
        val rule = AutoStartRule(zone = zone)
        assertTrue(rule.shouldTrigger(at(5, 9), at(4, 9), at(4, 9)))
        assertFalse(rule.shouldTrigger(at(5, 9), at(5, 8), null))
        assertFalse(rule.shouldTrigger(at(5, 13), null, at(5, 9)))
        assertFalse(rule.shouldTrigger(at(5, 20), null, null))
    }
}
