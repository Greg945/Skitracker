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

    /** Späte Hütte: Der Tag läuft weiter bis zur Talabfahrt (iOS 4.27). */
    @Test
    fun longBreakOnTheMountainDoesNotEndTheDay() {
        val zone = java.time.ZoneId.of("Europe/Vienna")
        val rule = AutoStopRule(zone = zone)
        fun at(h: Int, m: Int = 0) = java.time.ZonedDateTime.of(2026, 1, 17, h, m, 0, 0, zone).toEpochSecond().toDouble()
        kotlin.test.assertNull(rule.shouldStop(at(15), at(14, 10), null, onMountain = true))
        kotlin.test.assertEquals(AutoStopRule.Reason.IDLE_IN_AFTERNOON, rule.shouldStop(at(15), at(14, 10), null, onMountain = false))
        kotlin.test.assertEquals(AutoStopRule.Reason.IDLE_IN_AFTERNOON, rule.shouldStop(at(19), at(16), null, onMountain = true))

        val level = ValleyLevel(com.greg.skitracker.core.Fixtures.ischgl)
        kotlin.test.assertEquals(5, level.stations.size)
        kotlin.test.assertTrue(level.isOnMountain(com.greg.skitracker.core.domain.GeoPoint(46.983, 10.32), 2320.0))
        kotlin.test.assertFalse(level.isOnMountain(com.greg.skitracker.core.domain.GeoPoint(47.012, 10.293), 1380.0))
        kotlin.test.assertFalse(level.isOnMountain(com.greg.skitracker.core.domain.GeoPoint(46.944, 10.358), 1845.0))
    }

    /** Vergessener Tag: endet am Abend auch ohne Auto-Stopp, eine lange Mittagspause nie (iOS 4.37). */
    @Test
    fun forgottenDayEndsInTheEvening() {
        val zone = java.time.ZoneId.of("Europe/Vienna")
        val rule = AutoStopRule(zone = zone)
        fun at(d: Int, h: Int) = java.time.ZonedDateTime.of(2026, 1, d, h, 0, 0, 0, zone).toEpochSecond().toDouble()
        kotlin.test.assertFalse(rule.isForgotten(at(17, 15), at(17, 10)))
        kotlin.test.assertFalse(rule.isForgotten(at(17, 19), at(17, 16)))
        kotlin.test.assertTrue(rule.isForgotten(at(17, 21), at(17, 17)))
        kotlin.test.assertTrue(rule.isForgotten(at(18, 1), at(17, 20)))
    }
}
