package com.greg.skitracker.core.routing

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.analysis.TechniqueTotals
import com.greg.skitracker.core.geo.GeoMath
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Navigation starten, verfolgen, neu planen und beenden; Trendlinie der Verlauf-Trends. */
class NavigationServiceTest {
    private val resort get() = Fixtures.ischgl

    @Test
    fun previewStartFollowAndStop() = runBlocking {
        var saved: SkiNetwork.Ability? = null
        val nav = NavigationService(this, SkiNetwork.Ability.INTERMEDIATE, saveAbility = { saved = it })
        val start = resort.lifts.first { it.groupKey == "lift:A2" }.line.first()
        val route = assertNotNull(nav.preview("lift:B4", start, resort))
        assertFalse(nav.state.value.isActive)
        nav.start(route, "lift:B4", start)
        val s = nav.state.value
        assertTrue(s.isActive)
        assertEquals("lift:B4", s.goalKey)
        assertEquals(1, s.cue)
        // Mitten auf der Route: Fortschritt wächst, kein Neuplanen.
        nav.update(route.line[route.line.size / 2])
        assertTrue(nav.state.value.progress!!.along > 0)
        assertEquals(0, nav.state.value.reroutes)
        // Weit daneben: neu planen.
        nav.update(GeoMath.destination(route.line[route.line.size / 2], 90.0, 400.0))
        coroutineContext[kotlinx.coroutines.Job]?.children?.forEach { it.join() }
        assertEquals(1, nav.state.value.reroutes)
        // Außerhalb des Skigebiets (daheim): Fortschritt bleibt, kein Neuplanen.
        val before = nav.state.value.progress
        nav.update(com.greg.skitracker.core.domain.GeoPoint(48.14, 11.58))
        assertEquals(before, nav.state.value.progress)
        assertEquals(1, nav.state.value.reroutes)
        nav.setAbility(SkiNetwork.Ability.EASY)
        assertEquals(SkiNetwork.Ability.EASY, saved)
        nav.stop()
        assertNull(nav.state.value.route)
        coroutineContext[kotlinx.coroutines.Job]?.children?.forEach { it.join() }
        Unit
    }

    /** Der Betriebsschluss wird je Lift einmal angesagt, nach der laufenden Ansage (iOS 4.74). */
    @Test
    fun closingLiftIsSpokenOnce() = runBlocking {
        val nav = NavigationService(this)
        val said = mutableListOf<String>()
        nav.speakAfter = { said += it }
        nav.closingRisk = { _, _, _ -> RouteTimetable.Risk("lift:B3", "B3 Idjochbahn", 16 * 3600.0, 16 * 3600.0 + 300) }
        val start = resort.lifts.first { it.groupKey == "lift:A2" }.line.first()
        val route = assertNotNull(nav.preview("lift:B4", start, resort))
        nav.start(route, "lift:B4", start)
        nav.update(start); nav.update(start)
        assertEquals(listOf("Achtung, Idjochbahn schließt um 16:00 Uhr. Das geht sich nicht aus."), said)
        assertEquals("Achtung, Idjochbahn schließt um 16:00 Uhr. Das wird knapp.",
            NavigationVoice.text(NavigationVoice.Moment.Closing(RouteTimetable.Risk("lift:B3", "B3 Idjochbahn", 16 * 3600.0, 16 * 3600.0 - 60)), null, ""))
        nav.stop()
    }

    /** Schließt unterwegs ein Lift auf der Route, geht es anders weiter oder man erfährt es. */
    @Test
    fun closureOnTheRouteLeadsAroundIt() = runBlocking {
        suspend fun settle() { coroutineContext[kotlinx.coroutines.Job]?.children?.forEach { it.join() } }
        val nav = NavigationService(this, initialSpeaks = false)
        val idalp = com.greg.skitracker.core.domain.GeoPoint(46.98, 10.3215)
        val first = assertNotNull(nav.preview("lift:D1", idalp, resort))
        val lift = first.steps.drop(1).first { it.kind == SkiRoute.Step.Kind.Lift && it.key != "lift:D1" }.key!!
        nav.start(first, "lift:D1", idalp)
        nav.update(idalp); settle()
        assertEquals(0, nav.state.value.reroutes)

        nav.closedGroups = { setOf(lift) }
        nav.update(idalp); settle()
        val s = nav.state.value
        assertTrue(s.route!!.steps.none { it.key == lift } || s.blocked == listOf(resort.titleForGroup(lift)))
        assertEquals("lift:D1", s.goalKey)

        // Alles zu: kein anderer Weg, die alte Route bleibt, und nach dem Öffnen verschwindet der Hinweis.
        nav.start(first, "lift:D1", idalp)
        val all = resort.lifts.map { it.groupKey }.toSet()
        nav.closedGroups = { all }
        nav.update(idalp); settle()
        assertEquals(first, nav.state.value.route)
        assertTrue(nav.state.value.blocked.isNotEmpty())
        nav.closedGroups = { emptySet() }
        nav.update(idalp)
        assertTrue(nav.state.value.blocked.isEmpty())
    }

    @Test
    fun trendLineThroughValues() {
        assertNull(TechniqueTotals.trend(listOf(5.0)))
        val (a, b) = assertNotNull(TechniqueTotals.trend(listOf(1.0, 2.0, 3.0, 4.0)))
        assertEquals(1.0, a, 1e-9)
        assertEquals(4.0, b, 1e-9)
        val (c, d) = assertNotNull(TechniqueTotals.trend(listOf(3.0, 3.0, 3.0)))
        assertEquals(3.0, c, 1e-9)
        assertEquals(3.0, d, 1e-9)
    }
}

class NavigationVoiceTest {
    @Test
    fun spokenNamesReadWell() {
        kotlin.test.assertEquals("Piste 14 a, Idjochabfahrt", NavigationVoice.spoken("14a Idjochabfahrt"))
        kotlin.test.assertEquals("Piste 1", NavigationVoice.spoken("Piste 1"))
        kotlin.test.assertEquals("Idjochbahn", NavigationVoice.spoken("B3 Idjochbahn"))
        kotlin.test.assertEquals("den Skiweg", NavigationVoice.spoken("Skiweg"))
        kotlin.test.assertEquals("Idjochbahn ist zu. Neue Route.", NavigationVoice.text(NavigationVoice.Moment.Detour(listOf("B3 Idjochbahn")), null, ""))
        kotlin.test.assertEquals(
            "Achtung, Idjochbahn und Piste 7 sind zu. Ich finde keinen anderen Weg.",
            NavigationVoice.text(NavigationVoice.Moment.Blocked(listOf("B3 Idjochbahn", "Piste 7")), null, ""),
        )
        kotlin.test.assertEquals("Du bist da: Ischgl.", NavigationVoice.text(NavigationVoice.Moment.Arrived, null, "Ischgl"))
    }
}
