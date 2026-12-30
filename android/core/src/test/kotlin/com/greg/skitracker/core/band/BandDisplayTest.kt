package com.greg.skitracker.core.band

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.Segment
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class BandDisplayTest {
    private val run = Segment(SegmentKind.RUN, 0.0, 192.0, 0, 9, 2_100.0, 0.0, 430.0, 62 / 3.6)
    private val riding = BandValues(
        BandValues.Activity.RUN, speed = 47 / 3.6, topSpeed = 68 / 3.6, distance = 24_900.0, descent = 5_230.0, runs = 8, run = run,
        altitude = 2_432.0, temperature = -6.6, place = "Piste 11", phoneBattery = 0.63,
    )

    private fun BandDisplay.titles(v: BandValues) = tick(v).last().let { it["title"] to it["subtitle"] }

    @Test
    fun everyBroadcastCarriesOneKindOfValue() {
        val out = BandDisplay().tick(riding)
        assertEquals(3, out.size)
        assertEquals(mapOf<String, Any>("value" to 47, "max" to 68, "min" to -7, "icon" to 800, "mode" to 63), out[0])
        assertEquals(mapOf<String, Any>("percent" to 47), out[1])
        assertEquals(setOf("title", "subtitle", "state", "volume", "volumeMax"), out[2].keys)
        assertEquals(69, out[2]["volume"])
    }

    @Test
    fun valuesStayInTheRangeOfTheBand() {
        val out = BandDisplay().tick(riding.copy(speed = 130 / 3.6, topSpeed = 140 / 3.6))
        assertEquals(99, out[0]["value"])
        assertEquals(127, out[0]["max"])
        assertEquals(99, out[1]["percent"])
        // Ohne GPS darf kein altes Tempo stehen bleiben
        val lost = BandDisplay().tick(riding.copy(activity = BandValues.Activity.NO_GPS))
        assertEquals(0, lost[0]["value"])
        assertEquals(741, lost[0]["icon"])
        assertEquals(0, lost[1]["percent"])
    }

    @Test
    fun faceIsSentEverySecondWithTheRealSpeed() {
        val d = BandDisplay()
        assertEquals(d.tick(riding), d.tick(riding))   // auch unverändert
        // Wärmer als das Tempo: nichts umrechnen, das macht Gadgetbridge IMU
        val slow = d.tick(riding.copy(speed = 3 / 3.6, temperature = 8.0))[0]
        assertEquals(3, slow["value"]); assertEquals(8, slow["min"])
        // Der Tacho kann kurz über dem geglätteten Höchsttempo liegen
        assertEquals(70, d.tick(riding.copy(speed = 70 / 3.6))[0]["max"])
        assertFalse("min" in d.tick(riding.copy(temperature = null))[0])
    }

    @Test
    fun endsWithReadyAndNoSpeed() {
        val d = BandDisplay()
        d.tick(riding)
        assertEquals(listOf(mapOf<String, Any>("value" to 0, "max" to 68, "min" to -7, "icon" to 601, "mode" to 63), mapOf("percent" to 0)), d.ready())
        assertEquals(601, BandDisplay().ready()[0]["icon"])   // auch ohne einen einzigen Wert
    }

    @Test
    fun buttonsTurnPages() {
        val d = BandDisplay()
        assertNull(d.button("next"))       // noch keine Werte
        assertEquals("Piste 11" to "Strecke 24,9 km", d.titles(riding))
        assertEquals("Handy-Akku 63 %" to "Höhe 2.432 m", assertNotNull(d.button("next")).let { it["title"] to it["subtitle"] })
        assertEquals("Abfahrt 8: max 62 km/h", d.button("next")?.get("title"))
        assertEquals("430 m tief | 2,1 km | 3:12 min", d.titles(riding).second)
        assertEquals("8 Abfahrten | 24,9 km", d.button("next")?.get("title"))
        assertEquals("Piste 11", d.button("next")?.get("title"))   // ohne Navi keine Navi-Seite
        assertEquals("8 Abfahrten | 24,9 km", d.button("previous")?.get("title"))
        assertEquals("Piste 11", d.button("pause")?.get("title"))
        assertNull(d.button("stop"))
    }

    @Test
    fun navigationPageDisappearsWithTheRoute() {
        val d = BandDisplay()
        val guided = riding.copy(navigation = BandValues.Navigation("320 m: Links auf Piste 14", "Noch 2,1 km bis Idalp"))
        d.tick(guided)
        assertEquals("320 m: Links auf Piste 14", d.button("previous")?.get("title"))
        assertEquals("Piste 11", d.titles(riding).first)
    }

    @Test
    fun liftShowsTheWayToTheTop() {
        val v = riding.copy(activity = BandValues.Activity.LIFT, speed = 5.0, place = "A1 Silvrettabahn", liftFraction = 0.4)
        val music = BandDisplay().tick(v).last()
        assertEquals("A1 Silvrettabahn", music["title"])
        assertEquals("Strecke 24,9 km", music["subtitle"])
        assertEquals(40, music["volume"])
    }

    @Test
    fun startPageWithoutAPlace() {
        assertEquals("Pause", BandDisplay().titles(riding.copy(activity = BandValues.Activity.PAUSE, place = null)).first)
        // Ohne GPS keinen alten Ort zeigen
        assertEquals("Kein GPS", BandDisplay().titles(riding.copy(activity = BandValues.Activity.NO_GPS)).first)
        val place = com.greg.skitracker.core.safety.EmergencyLocator.Place("Auf Piste 12", "Bei der Talstation B3")
        assertEquals("Piste 12", place.short())
        assertEquals("Bei der Talstation B3", place.short(inLift = true))
    }

    @Test
    fun textKeepsOnlyWhatTheBandCanShow() {
        assertEquals("Höhe - \"Idalp\" | 5 °C", BandDisplay.clean("Höhe – „Idalp“ · 5\u00A0°C ⛷️"))
        assertEquals(60, BandDisplay.clean("x".repeat(100)).length)
    }
}
