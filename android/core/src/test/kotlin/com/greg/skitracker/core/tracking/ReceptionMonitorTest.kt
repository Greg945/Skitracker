package com.greg.skitracker.core.tracking

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class ReceptionMonitorTest {
    private fun ReceptionMonitor.feed(accuracy: Double, seconds: IntRange, riding: Boolean = true) {
        for (s in seconds) add(accuracy, 1_800_000_000.0 + s, riding)
    }

    @Test
    fun lastingPoorReceptionIsNoticedAndEnds() {
        val m = ReceptionMonitor()
        m.feed(40.0, 0..59)
        assertNull(m.poorAccuracy)   // noch zu kurz
        m.feed(40.0, 60..119)
        assertEquals(40.0, m.poorAccuracy ?: 0.0, 1.0)
        m.feed(5.0, 120..149)
        assertNotNull(m.poorAccuracy)   // flackert nicht
        m.feed(5.0, 150..299)
        assertNull(m.poorAccuracy)
    }

    @Test
    fun shortDropoutsAndLiftsDoNotCount() {
        val m = ReceptionMonitor()
        m.feed(5.0, 0..199)
        m.feed(65.0, 200..214)
        assertNull(m.poorAccuracy)
        m.feed(65.0, 215..899, riding = false)   // Gondel mit gedrosseltem GPS
        m.feed(6.0, 900..949)
        assertNull(m.poorAccuracy)
    }

    @Test
    fun invalidFixesCountAsPoor() {
        val m = ReceptionMonitor()
        m.feed(-1.0, 0..119)
        assertNotNull(m.poorAccuracy)
    }
}
