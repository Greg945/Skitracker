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
        val d = GeoMath.distance(GeoPoint(46.0, 10.0), GeoPoint(47.0, 10.0))
        assertEquals(111_195.0, d, 50.0)
    }
}
