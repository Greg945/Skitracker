package com.greg.skitracker.core.replay

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.tracking.DayAnalyzer
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class ReplayCheckTest {
    /** Der Selbsttest in den Einstellungen besteht auf allen mitgelieferten Tagen, mit und ohne Barometer (iOS 4.50). */
    @Test
    fun replayCheckPassesOnBundledDays() {
        val check = ReplayCheck(DayAnalyzer(resortFor = { Fixtures.ischgl }))
        var checked = 0
        for (name in Fixtures.replays) {
            val log = Fixtures.replay(name)
            val expected = log.header.expected ?: continue
            for (barometer in listOf(true, false))
                assertEquals(emptyList(), check.problems(check.run(log, barometer), expected), "$name, Barometer $barometer")
            val right = check.run(log, true)
            assertEquals(1, check.problems(right.copy(runs = right.runs + 1), expected).size)
            checked++
        }
        assertTrue(checked >= 2)
    }

    /** Schlechter Empfang ohne Barometer: Am echten Tag bleiben alle Abfahrten und Lifte erhalten (iOS 4.69). */
    @Test
    fun poorReceptionKeepsRunsAndLifts() {
        val log = Fixtures.replay("ischgl_real_day.skireplay")
        val check = ReplayCheck(DayAnalyzer(resortFor = { Fixtures.ischgl }, terrain = Fixtures.terrain))
        val normal = check.run(log, usesBarometer = false)
        for (level in PoorReception.levels) {
            assertEquals(level.apply(log, 1).entries, level.apply(log, 1).entries)
            assertNotEquals(level.apply(log, 1).entries, level.apply(log, 2).entries)
            val result = check.hardness(log, normal, level)
            assertEquals(result.outcomes.size, result.exact, level.title)
            assertTrue(result.distance < 0.03 && result.descent < 0.06, "${level.title}: ${result.distance} ${result.descent}")
        }
    }

    /** Auch wo Lifte und Gelände der Karte nicht zur Aufnahme passen, zerfällt bis 28 m keine Liftfahrt, und beim Anstehen kommen keine
     *  Höhenmeter dazu (Gerätetest vom 1.1.2027: 8 bis 11 statt 6 Lifte, Höhenmeter bis 20 % zu viel). */
    @Test
    fun poorReceptionKeepsLiftsTheMapDoesNotKnow() {
        val log = Fixtures.replay("ischgl_synthetic_day.skireplay")
        for (check in listOf(ReplayCheck(DayAnalyzer(resortFor = { Fixtures.ischgl }, terrain = Fixtures.terrain)), ReplayCheck(DayAnalyzer()))) {
            val normal = check.run(log, usesBarometer = false)
            for (level in PoorReception.levels.take(3)) {
                val result = check.hardness(log, normal, level)
                assertEquals(result.outcomes.size, result.exact, level.title)
                assertTrue(result.descent < 0.06, "${level.title}: ${result.descent}")
            }
        }
    }
}
