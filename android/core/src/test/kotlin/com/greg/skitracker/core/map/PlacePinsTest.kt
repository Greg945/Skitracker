package com.greg.skitracker.core.map

import com.greg.skitracker.core.Fixtures
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.geo.LocalProjection
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Schildchen der Hütten und WCs auf der Karte (echtes Ischgl-Paket), wie `PlacePinsTests.swift`. */
class PlacePinsTest {
    private val places = ResortPlace.parse(File(System.getProperty("resortDir") ?: "../../ios/Skitracker/Resources/Resorts", "ischgl/ischgl.pois.json").readText())
        .places.filter { it.kind != ResortPlace.Kind.RESCUE }
    private val hut = ResortPlace("h", ResortPlace.Kind.HUT, "Alm", 46.97, 10.32)

    /** Einfache Projektion: so viele Meter je dp. */
    private fun screen(metersPerPoint: Double): (GeoPoint) -> PlacePins.Spot {
        val projection = LocalProjection(GeoPoint(46.97, 10.32))
        return { p -> projection.project(p).let { PlacePins.Spot(it.east / metersPerPoint, -it.north / metersPerPoint) } }
    }

    @Test
    fun toiletAtAHutStandsBesideIt() {
        val all = PlacePins.of(places)
        assertEquals(places.size, all.pins.size)
        assertTrue(all.pins.any { it.isBeside })
        assertTrue(all.pins.filter { it.place.kind == ResortPlace.Kind.HUT }.none { it.isBeside })
        // Ohne Hütten auf der Karte steht jedes WC an seinem Ort.
        assertTrue(PlacePins.of(places.filter { it.kind == ResortPlace.Kind.TOILET }).pins.none { it.isBeside })
    }

    /** Hütte und WC im selben Haus lassen sich trotzdem einzeln antippen, auch in der Übersicht. */
    @Test
    fun bothCanBeTapped() {
        val pins = PlacePins.of(listOf(hut, ResortPlace("t", ResortPlace.Kind.TOILET, null, 46.9701, 10.3201)))
        for ((meters, scale) in listOf(5.0 to 1.0, 45.0 to 0.6)) {
            val toScreen = screen(meters)
            for (pin in pins.pins) assertEquals(pin.place, pins.pick(PlacePins.center(pin, toScreen(pin.place.point), scale), scale, toScreen))
        }
    }

    @Test
    fun tapBesideThePinsFindsNothing() {
        val toScreen = screen(5.0)
        val c = toScreen(hut.point)
        val pins = PlacePins.of(listOf(hut))
        assertEquals(hut, pins.pick(PlacePins.Spot(c.x + 20, c.y), 1.0, toScreen))
        assertNull(pins.pick(PlacePins.Spot(c.x + 24, c.y), 1.0, toScreen))
        assertNull(PlacePins.NONE.pick(c, 1.0, toScreen))
    }

    @Test
    fun pinsGrowWithTheZoom() {
        assertEquals(0.6, PlacePins.scale(8.0))
        assertTrue(PlacePins.scale(11.5) > 0.6 && PlacePins.scale(11.5) < 1)
        assertEquals(1.0, PlacePins.scale(16.0))
    }

    @Test
    fun surroundingsNamePisteAndLift() {
        val around = PlaceSurroundings.of(places.first { it.name == "Alp Trida" }, Fixtures.ischgl)
        assertFalse(around.piste?.ref.isNullOrEmpty())
        assertNotNull(around.lift)
        // Weit weg vom Gebiet gibt es nichts zu nennen.
        assertEquals(PlaceSurroundings(null, null), PlaceSurroundings.of(ResortPlace("x", ResortPlace.Kind.HUT, "Fern", 47.2, 10.9), Fixtures.ischgl))
    }

    @Test
    fun selectedPlaceGetsItsOwnImage() {
        val json = MapTrack.placesGeoJson(PlacePins.of(listOf(hut)), hut.key)
        assertTrue("place-hut-selected" in json && "Alm" in json)
        assertFalse("selected" in MapTrack.placesGeoJson(PlacePins.of(listOf(hut)), null))
    }
}
