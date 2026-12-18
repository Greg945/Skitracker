package com.greg.skitracker.core.geo

import com.greg.skitracker.core.domain.GeoPoint
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** Geometrie-Helfer. Gegenstück zu `ios/Skitracker/Core/Geo/GeoMath.swift`. */
object GeoMath {
    /** Mittlerer Erdradius in Metern. */
    const val EARTH_RADIUS_M = 6_371_008.8

    /** Großkreis-Abstand zweier Punkte in Metern (Haversine). */
    fun distance(a: GeoPoint, b: GeoPoint): Double {
        val lat1 = Math.toRadians(a.latitude)
        val lat2 = Math.toRadians(b.latitude)
        val dLat = lat2 - lat1
        val dLon = Math.toRadians(b.longitude - a.longitude)
        val h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * EARTH_RADIUS_M * asin(sqrt(h.coerceIn(0.0, 1.0)))
    }
}
