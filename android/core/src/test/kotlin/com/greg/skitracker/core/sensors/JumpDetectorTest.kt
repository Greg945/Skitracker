package com.greg.skitracker.core.sensors

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Sprünge an künstlichen Verläufen, so unruhig wie in echten Aufnahmen (Handy in der Tasche), bei allen Messraten der Profile. */
class JumpDetectorTest {
    private val rates = listOf(25.0, 50.0, 100.0)

    private fun jumps(rate: Double, seconds: Double = 6.0, g: (Double) -> Double): List<Double> {
        val detector = JumpDetector()
        return (0 until (seconds * rate).toInt()).mapNotNull { i -> detector.add(5000 + i / rate, g(i / rate)) }
    }

    /** Unruhe auf dem Schnee: rüttelt um 1 g. */
    private fun chatter(t: Double) = 1 + 0.35 * sin(t * 47) + 0.25 * sin(t * 83)

    @Test
    fun findsAJumpThatIsNeverQuiteWeightless() = rates.forEach { rate ->
        // 0,5 s in der Luft bei 0,2–0,45 g: Die alte Regel (durchgehend unter 0,35 g) fand hier nichts.
        val found = jumps(rate) { t -> if (t in 2.0..<2.5) 0.32 + 0.12 * sin(t * 40) else if (t in 2.5..<2.65) 2.6 else chatter(t) }
        assertEquals(1, found.size)
        assertTrue(abs(found.first() - 0.5) <= 0.09)
    }

    @Test
    fun oneSpikeInTheAirDoesNotSplitTheJump() = rates.forEach { rate ->
        val spike = (2.3 * rate).roundToInt()
        val found = jumps(rate) { t ->
            if ((t * rate).roundToInt() == spike) 1.3 else if (t in 2.0..<2.6) 0.2 else if (t in 2.6..<2.75) 2.2 else 1.0
        }
        assertEquals(1, found.size)
        assertTrue(abs(found.first() - 0.6) <= 0.09)
    }

    @Test
    fun runningAndBumpsAreNoJumps() = rates.forEach { rate ->
        // Laufen: 0,17 s Flug, dann ein kräftiger Schritt
        assertTrue(jumps(rate) { t -> if (t % 0.36 < 0.17) 0.25 else 1.8 }.isEmpty())
        // Rütteln auf harter Piste
        assertTrue(jumps(rate, g = ::chatter).isEmpty())
        // Entlasten beim Schwung: leichter, aber nie in der Luft
        assertTrue(jumps(rate) { t -> 1 + 0.5 * sin(t * 2 * PI / 1.4) }.isEmpty())
    }

    @Test
    fun noLandingOrTooLongIsNoJump() {
        assertTrue(jumps(50.0) { if (it in 2.0..<2.5) 0.2 else 1.0 }.isEmpty())
        assertTrue(jumps(50.0, seconds = 9.0) { if (it in 2.0..<6.5) 0.05 else if (it in 6.5..<6.7) 5.0 else 1.0 }.isEmpty())
    }

    @Test
    fun sensorPauseIsNoJump() {
        val detector = JumpDetector()
        val found = (0 until 5).mapNotNull { detector.add(it * 0.04, 0.2) } + (0 until 20).mapNotNull { detector.add(1 + it * 0.04, 2.0) }
        assertTrue(found.isEmpty())
    }

    @Test
    fun twoJumpsInARow() {
        val found = jumps(50.0) { t ->
            if (t in 1.0..<1.4 || t in 2.0..<2.7) 0.2 else if (t in 1.4..<1.55 || t in 2.7..<2.85) 2.5 else 1.0
        }
        assertEquals(2, found.size)
    }
}
