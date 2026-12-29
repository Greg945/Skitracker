package com.greg.skitracker.core.band

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BandDisplayTest {
    private val run = Segment(SegmentKind.RUN, 0.0, 192.0, 0, 9, 2_100.0, 0.0, 430.0, 62 / 3.6)
    private val riding = BandValues(
        BandValues.Activity.RUN, speed = 47 / 3.6, topSpeed = 68 / 3.6, distance = 24_900.0, descent = 5_230.0, runs = 8, run = run,
        altitude = 2_432.0, place = "Piste 11", phoneBattery = 0.63,
    )

    private fun BandDisplay.titles(v: BandValues, now: Double) = tick(v, now).last().let { it["title"] to it["subtitle"] }

    @Test
    fun everyBroadcastCarriesOneKindOfValue() {
        val out = BandDisplay().tick(riding, 0.0)
        assertEquals(3, out.size)
        assertEquals(mapOf<String, Any>("percent" to 47), out[0])
        assertEquals(mapOf<String, Any>("max" to 68, "min" to 24, "value" to 24, "mode" to 63, "icon" to 800), out[1])
        assertEquals(setOf("title", "subtitle", "state", "volume", "volumeMax"), out[2].keys)
        assertEquals(69, out[2]["volume"])
    }

    @Test
    fun valuesStayInTheRangeOfTheBand() {
        val out = BandDisplay().tick(riding.copy(speed = 130 / 3.6, topSpeed = 140 / 3.6, distance = 200_000.0), 0.0)
        assertEquals(99, out[0]["percent"])
        assertEquals(127, out[1]["max"])
        assertEquals(127, out[1]["min"])
        // Ohne GPS darf kein altes Tempo stehen bleiben
        val lost = BandDisplay().tick(riding.copy(activity = BandValues.Activity.NO_GPS), 0.0)
        assertEquals(0, lost[0]["percent"])
        assertEquals(741, lost[1]["icon"])
    }

    @Test
    fun weatherFieldsAreSentRarely() {
        val d = BandDisplay()
        fun sent(v: BandValues, now: Double) = d.tick(v, now).any { "max" in it }
        assertTrue(sent(riding, 0.0))
        val lift = riding.copy(activity = BandValues.Activity.LIFT)
        assertFalse(sent(lift, 5.0))       // Änderung, aber zu früh
        assertTrue(sent(lift, 15.0))
        assertFalse(sent(lift, 60.0))      // unverändert
        assertTrue(sent(lift, 75.0))
    }

    @Test
    fun buttonsTurnPages() {
        val d = BandDisplay()
        assertNull(d.button("next"))       // noch keine Werte
        assertEquals("47 km/h" to "Piste 11 | Max 68", d.titles(riding, 0.0))
        assertEquals("Abfahrt 8: max 62 km/h", d.button("next")?.get("title"))
        assertEquals("430 m tief | 2,1 km | 3:12 min", d.titles(riding, 1.0).second)
        assertEquals("8 Abfahrten | 24,9 km", d.button("next")?.get("title"))
        assertEquals("Höhe 2.432 m" to "Handy-Akku 63 %", assertNotNull(d.button("next")).let { it["title"] to it["subtitle"] })
        assertEquals("47 km/h", d.button("next")?.get("title"))   // ohne Navi keine Navi-Seite
        assertEquals("Höhe 2.432 m", d.button("previous")?.get("title"))
        assertEquals("47 km/h", d.button("pause")?.get("title"))
        assertNull(d.button("stop"))
    }

    @Test
    fun navigationPageDisappearsWithTheRoute() {
        val d = BandDisplay()
        val guided = riding.copy(navigation = BandValues.Navigation("320 m: Links auf Piste 14", "Noch 2,1 km bis Idalp"))
        d.tick(guided, 0.0)
        assertEquals("320 m: Links auf Piste 14", d.button("previous")?.get("title"))
        assertEquals("47 km/h", d.titles(riding, 1.0).first)
    }

    @Test
    fun liftShowsTheWayToTheTop() {
        val v = riding.copy(activity = BandValues.Activity.LIFT, speed = 5.0, place = "A1 Silvrettabahn", liftFraction = 0.4, liftRemaining = 250.0)
        val music = BandDisplay().tick(v, 0.0).last()
        assertEquals("Lift, noch 4 min", music["title"])
        assertEquals("A1 Silvrettabahn", music["subtitle"])
        assertEquals(40, music["volume"])
    }

    @Test
    fun textKeepsOnlyWhatTheBandCanShow() {
        assertEquals("Höhe - \"Idalp\" | 5 °C", BandDisplay.clean("Höhe – „Idalp“ · 5\u00A0°C ⛷️"))
        assertEquals(60, BandDisplay.clean("x".repeat(100)).length)
    }
}
