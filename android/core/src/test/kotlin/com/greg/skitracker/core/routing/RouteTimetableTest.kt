package com.greg.skitracker.core.routing

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.status.LiftHours
import com.greg.skitracker.core.sun.SunService
import java.time.LocalDateTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RouteTimetableTest {
    /** Von der Idalp zu einem Lift, für den man vorher einen anderen braucht. */
    private val route: SkiRoute by lazy {
        val resort = Fixtures.ischgl
        val net = SkiNetwork(resort)
        val start = resort.lifts.first { it.groupKey == "lift:A1" }.line.last()
        SkiRoute(assertNotNull(net.route(start, net.goalNodes("lift:D1"), SkiNetwork.Ability.EXPERT)), resort, "D1")
    }
    private val noon = 12 * 3600.0

    @Test
    fun arrivalIsNowPlusTheRemainingTime() {
        val full = RouteTimetable.of(route, now = noon, closing = emptyMap())
        assertEquals(route.time, full.arrival - noon, 1.0)
        assertNull(full.risk)
        val half = RouteTimetable.of(route, along = route.distance / 2, now = noon, closing = emptyMap())
        assertTrue(half.arrival < full.arrival && half.arrival > noon)
        assertEquals(noon, RouteTimetable.of(route, along = route.distance + 500, now = noon, closing = emptyMap()).arrival, 1.0)
    }

    @Test
    fun warnsAboutALiftThatClosesBefore() {
        val lift = route.steps.first { it.kind == SkiRoute.Step.Kind.Lift }
        val key = lift.key!!
        val before = route.steps.takeWhile { it.index < lift.index }.sumOf { it.time }
        val closing = mapOf(key to 16 * 60)
        assertNull(RouteTimetable.of(route, now = noon, closing = closing).risk)
        val late = assertNotNull(RouteTimetable.of(route, now = 16 * 3600.0 + 60, closing = closing).risk)
        assertTrue(late.key == key && late.isTooLate)
        val tight = assertNotNull(RouteTimetable.of(route, now = 16 * 3600 - before - 120, closing = closing).risk)
        assertTrue(tight.key == key && !tight.isTooLate)
        // Mitten im Lift ist der Schluss egal, und „heute zu“ (0) regelt die Planung
        assertNotEquals(key, RouteTimetable.of(route, along = lift.offset + lift.distance / 2, now = 16 * 3600.0 + 60, closing = closing).risk?.key)
        assertNull(RouteTimetable.of(route, now = 16 * 3600.0 + 60, closing = mapOf(key to 0)).risk)
    }

    /** Die Route endet an der Talstation des Ziellifts, auch der muss dann noch fahren. */
    @Test
    fun warnsWhenTheGoalLiftIsClosed() {
        val late = assertNotNull(RouteTimetable.of(route, goalKey = "lift:D1", now = 16 * 3600.0, closing = mapOf("lift:D1" to 16 * 60)).risk)
        assertTrue(late.key == "lift:D1" && late.isTooLate)
        assertNull(RouteTimetable.of(route, goalKey = "lift:D1", now = noon, closing = mapOf("lift:D1" to 16 * 60)).risk)
    }

    @Test
    fun onlyDuringSkiingHours() {
        fun at(hour: Int) = LocalDateTime.of(2027, 1, 10, hour, 0).atZone(SunService.ZONE).toEpochSecond().toDouble()
        val hours = LiftHours("2027-01-10", "", mapOf("lift:D1" to listOf(9 * 60, 16 * 60)))
        assertNull(RouteTimetable.today(route, goalKey = "lift:D1", at = at(20), hours = hours, status = null))
        assertNull(assertNotNull(RouteTimetable.today(route, goalKey = "lift:D1", at = at(12), hours = hours, status = null)).risk)
        assertNotNull(assertNotNull(RouteTimetable.today(route, goalKey = "lift:D1", at = at(16), hours = hours, status = null)).riskText)
    }

    @Test
    fun clockIsRounded() {
        assertEquals("14:05", RouteTimetable.clock(14 * 3600.0 + 7 * 60))
        assertEquals("15:00", RouteTimetable.clock(14 * 3600.0 + 58 * 60))
        assertEquals("16:15", RouteTimetable.clock(16 * 3600.0 + 15 * 60, exact = true))
    }
}
