package com.greg.skitracker.core.geo

import kotlin.test.Test
import kotlin.test.assertEquals

class CompassTest {
    /** Spalten = Achsen des Handys (rechts, oben, aus dem Bildschirm) in Osten, Norden, oben. */
    private fun matrix(x: List<Int>, y: List<Int>, z: List<Int>) = FloatArray(9) { (listOf(x, y, z)[it % 3])[it / 3].toFloat() }

    private val north = listOf(0, 1, 0)
    private val east = listOf(1, 0, 0)
    private val south = listOf(0, -1, 0)
    private val west = listOf(-1, 0, 0)
    private val up = listOf(0, 0, 1)

    @Test
    fun flatPhoneUsesTopEdge() {
        assertEquals(0.0, Compass.heading(matrix(east, north, up)), 1e-6)
        assertEquals(90.0, Compass.heading(matrix(south, east, up)), 1e-6)
        assertEquals(270.0, Compass.heading(matrix(north, west, up)), 1e-6)
    }

    @Test
    fun uprightPhoneUsesBackCamera() {
        // Bildschirm zeigt nach Süden, man schaut nach Norden.
        assertEquals(0.0, Compass.heading(matrix(east, up, south)), 1e-6)
        assertEquals(90.0, Compass.heading(matrix(south, up, west)), 1e-6)
    }

    @Test
    fun turnedScreenUsesItsOwnTopEdge() {
        val flat = matrix(east, north, up)
        assertEquals(90.0, Compass.heading(flat, 1), 1e-6)
        assertEquals(180.0, Compass.heading(flat, 2), 1e-6)
        assertEquals(270.0, Compass.heading(flat, 3), 1e-6)
    }

    @Test
    fun differenceGoesTheShortWay() {
        assertEquals(20.0, Compass.difference(350.0, 10.0), 1e-9)
        assertEquals(20.0, Compass.difference(10.0, 350.0), 1e-9)
        assertEquals(180.0, Compass.difference(0.0, 180.0), 1e-9)
    }
}
