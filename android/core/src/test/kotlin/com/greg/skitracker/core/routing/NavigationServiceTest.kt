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
        kotlin.test.assertEquals("Du bist da: Ischgl.", NavigationVoice.text(NavigationVoice.Moment.Arrived, null, "Ischgl"))
    }
}
