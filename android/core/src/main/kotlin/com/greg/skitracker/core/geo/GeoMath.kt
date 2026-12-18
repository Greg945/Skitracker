package com.greg.skitracker.core.geo

import com.greg.skitracker.core.domain.GeoPoint
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

val Double.radians: Double get() = this * Math.PI / 180
val Double.degrees: Double get() = this * 180 / Math.PI

/** Geometrie-Hilfen auf der Kugel. Gegenstück zu `Core/Geo/GeoMath.swift`. */
object GeoMath {
    const val EARTH_RADIUS_M = 6_371_008.8

    /** Großkreis-Distanz in Metern (Haversine). */
    fun distance(a: GeoPoint, b: GeoPoint): Double {
        val lat1 = a.latitude.radians
        val lat2 = b.latitude.radians
        val dLat = lat2 - lat1
        val dLon = (b.longitude - a.longitude).radians
        val h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * EARTH_RADIUS_M * asin(min(1.0, sqrt(h)))
    }

    /** Anfangskurs von a nach b in Grad (0 = Nord, 90 = Ost). */
    fun bearing(a: GeoPoint, b: GeoPoint): Double {
        val lat1 = a.latitude.radians
        val lat2 = b.latitude.radians
        val dLon = (b.longitude - a.longitude).radians
        val y = sin(dLon) * cos(lat2)
        val x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x).degrees + 360).rem(360)
    }

    /** Punkt in [distance] Metern Richtung [bearing] (Grad). Eben genähert, für < 10 km. */
    fun destination(p: GeoPoint, bearing: Double, distance: Double): GeoPoint {
        val dNorth = distance * cos(bearing.radians)
        val dEast = distance * sin(bearing.radians)
        return GeoPoint(
            latitude = p.latitude + (dNorth / EARTH_RADIUS_M).degrees,
            longitude = p.longitude + (dEast / (EARTH_RADIUS_M * cos(p.latitude.radians))).degrees,
        )
    }

    /** Länge eines Linienzugs in Metern. */
    fun length(points: List<GeoPoint>): Double {
        var sum = 0.0
        for (i in 1 until points.size) sum += distance(points[i - 1], points[i])
        return sum
    }
}

/** Ost/Nord in Metern. */
data class Planar(val east: Double, val north: Double)

/** Lokale ebene Projektion (Ost/Nord in Metern) um einen Bezugspunkt. */
class LocalProjection(val origin: GeoPoint) {
    private val metersPerDegLat = GeoMath.EARTH_RADIUS_M * Math.PI / 180
    private val metersPerDegLon = metersPerDegLat * cos(origin.latitude.radians)

    fun project(p: GeoPoint) = Planar(
        (p.longitude - origin.longitude) * metersPerDegLon,
        (p.latitude - origin.latitude) * metersPerDegLat,
    )

    fun unproject(east: Double, north: Double) = GeoPoint(
        latitude = origin.latitude + north / metersPerDegLat,
        longitude = origin.longitude + east / metersPerDegLon,
    )
}
