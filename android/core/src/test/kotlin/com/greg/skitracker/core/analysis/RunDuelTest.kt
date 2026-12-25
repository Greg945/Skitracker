package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.math.abs
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Wie `RunDuelTests.swift`. */
class RunDuelTest {
    private val t0 = 1_800_000_000.0

    /** Abfahrt nach Norden mit Schwüngen; Tempo je Stelle, bei [stopAt] steht man. */
    private fun run(length: Double = 1500.0, swing: Double = 0.0, from: Double = 0.0, stopAt: Double? = null, stop: Int = 0, speed: (Double) -> Double): List<TrackPoint> {
        val projection = LocalProjection(GeoPoint(47.0, 10.3))
        val out = mutableListOf<TrackPoint>()
        var north = from; var t = t0; var waited = false
        fun add(v: Double) {
            out += TrackPoint(t, projection.unproject(swing * sin(north / 12), north), 2500 - north * 0.2, v, 5.0)
            t += 1
        }
        while (north <= length) {
            if (stopAt != null && north >= stopAt && !waited) { waited = true; repeat(stop) { add(0.0) } }
            val v = speed(north)
            add(v)
            north += v
        }
        return out
    }

    @Test fun constantSpeedsGiveTheExpectedGap() {
        val duel = assertNotNull(RunDuel.of(run { 10.0 }, run { 15.0 }))
        assertTrue(abs(duel.gap - duel.length * (1 / 10.0 - 1 / 15.0)) < 2)
        assertTrue(duel.length > 1400)
    }

    @Test fun findsTheSlowStretch() {
        val duel = assertNotNull(RunDuel.of(run { if (it >= 600 && it < 800) 5.0 else 12.0 }, run { 12.0 }))
        val worst = assertNotNull(duel.worst)
        assertTrue(abs(worst.from - 600) <= 75, "${worst.from}")
        assertTrue(abs(worst.change - 200 * (1 / 5.0 - 1 / 12.0)) < 4, "${worst.change}")
        assertNull(duel.best)
    }

    @Test fun wideTurnsStayAligned() {
        val duel = assertNotNull(RunDuel.of(run(swing = 12.0) { 10.0 }, run { 10.0 }))
        assertTrue(abs(duel.gap) < 5, "${duel.gap}")
    }

    @Test fun countsStandingAndLaterStart() {
        val duel = assertNotNull(RunDuel.of(run(stopAt = 700.0, stop = 30) { 12.0 }, run(from = 200.0) { 12.0 }))
        assertTrue(abs(duel.stopped - 30) <= 2, "${duel.stopped}")
        assertTrue(duel.otherStopped == 0.0)
        assertTrue(abs(duel.gap - 30) < 3, "${duel.gap}")
    }

    @Test fun differentPlacesCannotBeCompared() {
        assertNull(RunDuel.of(run { 12.0 }, run(length = 6000.0, from = 5000.0) { 12.0 }))
    }
}
