package com.greg.skitracker.core.geo

import com.greg.skitracker.core.domain.GeoPoint
import kotlin.test.Test
import kotlin.test.assertEquals

class GeoMathTest {
    @Test
    fun samePointHasZeroDistance() {
        val p = GeoPoint(46.9692, 10.2934)
        assertEquals(0.0, GeoMath.distance(p, p), 1e-9)
    }

    @Test
    fun oneDegreeLatitudeIsAbout111Km() {
        assertEquals(111_195.0, GeoMath.distance(GeoPoint(46.0, 10.0), GeoPoint(47.0, 10.0)), 50.0)
    }

    @Test
    fun bearingAndDestinationAgree() {
        val a = GeoPoint(46.98, 10.31)
        val b = GeoMath.destination(a, 90.0, 1000.0)
        assertEquals(1000.0, GeoMath.distance(a, b), 2.0)
        assertEquals(90.0, GeoMath.bearing(a, b), 0.5)
    }
}
