package com.greg.skitracker.core.routing

import com.greg.skitracker.core.Fixtures
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Welche Pisten an einer Bergstation losgehen, an den echten Daten von Ischgl. */
class LiftExitsTest {
    private val resort = Fixtures.ischgl
    private val exits = LiftExits(resort, SkiNetwork(resort))

    @Test
    fun greitspitzHasItsPistes() {
        val refs = exits.ofLift("lift:B4").map { it.ref }.toSet()
        assertTrue(refs.containsAll(listOf("13", "14", "14a", "70", "72")), refs.toString())
        assertFalse("40" in refs)   // beginnt weit weg auf der anderen Seite des Gebiets
    }

    @Test
    fun nearestFirstWithinTheLimit() {
        for (key in resort.lifts.map { it.groupKey }.toSet()) {
            val distances = exits.ofLift(key).map { it.distance }
            assertEquals(distances.sorted(), distances)
            assertTrue(distances.all { it <= LiftExits.Tuning().maxDistance })
        }
        assertTrue(exits.ofLift("lift:gibt es nicht").isEmpty())
    }

    /** Beide Richtungen sagen dasselbe. */
    @Test
    fun pisteKnowsItsLifts() {
        val lifts = exits.liftsTo("piste:40")
        assertTrue("lift:D1" in lifts && "lift:E4" in lifts, lifts.toString())
        for (lift in lifts) assertTrue(exits.ofLift(lift).any { it.key == "piste:40" })
        assertTrue(exits.liftsTo("piste:39").isEmpty())   // liegt weiter unten, kein Lift führt direkt hin
    }
}
