package com.greg.skitracker.core.geo

import kotlinx.serialization.Serializable
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Lokales Ost-Nord-Oben-System (ENU) an einem Ursprung, über WGS84 → ECEF → ENU (wie `LocalFrame.swift`).
 * Genau genug für eine Abfahrt (einige km), anders als die Kugel-Näherung in [GeoMath].
 */
@Serializable
data class LocalFrame(val latitude: Double, val longitude: Double, val altitude: Double) {
    data class Enu(val e: Double, val n: Double, val u: Double)
    data class Geodetic(val latitude: Double, val longitude: Double, val altitude: Double)

    /** (Ost, Nord, Oben) in Metern. */
    fun enu(latitude: Double, longitude: Double, altitude: Double): Enu {
        val o = ecef(this.latitude, this.longitude, this.altitude)
        val p = ecef(latitude, longitude, altitude)
        val dx = p[0] - o[0]
        val dy = p[1] - o[1]
        val dz = p[2] - o[2]
        val la = Math.toRadians(this.latitude)
        val lo = Math.toRadians(this.longitude)
        val e = -sin(lo) * dx + cos(lo) * dy
        val n = -sin(la) * cos(lo) * dx - sin(la) * sin(lo) * dy + cos(la) * dz
        val u = cos(la) * cos(lo) * dx + cos(la) * sin(lo) * dy + sin(la) * dz
        return Enu(e, n, u)
    }

    /** Zurück nach Breite, Länge (Grad) und Höhe (m). */
    fun geodetic(e: Double, n: Double, u: Double): Geodetic {
        val la = Math.toRadians(latitude)
        val lo = Math.toRadians(longitude)
        val o = ecef(latitude, longitude, altitude)
        val x = o[0] - sin(lo) * e - sin(la) * cos(lo) * n + cos(la) * cos(lo) * u
        val y = o[1] + cos(lo) * e - sin(la) * sin(lo) * n + cos(la) * sin(lo) * u
        val z = o[2] + cos(la) * n + sin(la) * u
        val lon = atan2(y, x)
        val p = sqrt(x * x + y * y)
        var lat = atan2(z, p * (1 - E2))
        var h = 0.0
        repeat(5) {
            val s = sin(lat)
            val nn = A / sqrt(1 - E2 * s * s)
            h = p / cos(lat) - nn
            lat = atan2(z, p * (1 - E2 * nn / (nn + h)))
        }
        return Geodetic(Math.toDegrees(lat), Math.toDegrees(lon), h)
    }

    companion object {
        private const val A = 6_378_137.0
        private const val F = 1 / 298.257223563
        private const val E2 = F * (2 - F)

        fun ecef(latitude: Double, longitude: Double, altitude: Double): DoubleArray {
            val la = Math.toRadians(latitude)
            val lo = Math.toRadians(longitude)
            val s = sin(la)
            val n = A / sqrt(1 - E2 * s * s)
            return doubleArrayOf(
                (n + altitude) * cos(la) * cos(lo), (n + altitude) * cos(la) * sin(lo), (n * (1 - E2) + altitude) * s,
            )
        }

        /** Normalschwere (Somigliana) mit Freiluft-Korrektur, m/s². */
        fun normalGravity(latitude: Double, altitude: Double): Double {
            val s2 = sin(Math.toRadians(latitude)).pow(2)
            val g0 = 9.7803253359 * (1 + 0.00193185265241 * s2) / sqrt(1 - 0.00669437999013 * s2)
            return g0 - 3.086e-6 * altitude
        }
    }
}

/**
 * Höhenmodell des Geländes (wie `ElevationModel.swift`). Core kennt nur diese Schnittstelle; die Umsetzung
 * (Kacheln aus `terrain.pmtiles`) liegt in der App.
 */
fun interface ElevationModel {
    /** Geländehöhe (m über Meer) an einer Stelle, null außerhalb der Daten. */
    fun elevation(latitude: Double, longitude: Double): Double?

    /** Gröbere Höhe, die auch weit außerhalb des Skigebiets reicht (Berghorizont). */
    fun coarseElevation(latitude: Double, longitude: Double): Double? = elevation(latitude, longitude)

    data class Slope(val degrees: Double, val fallLine: Double)

    /**
     * Hangneigung (Grad) und Falllinie (Azimut in Grad, wohin es bergab geht) aus der Höhe ringsum.
     * [step]: Abstand der Stützstellen (m), etwa eine Rasterweite des Modells.
     */
    fun slope(latitude: Double, longitude: Double, step: Double = 15.0): Slope? {
        val dLat = step / 111_195
        val dLon = step / (111_195 * cos(Math.toRadians(latitude)))
        val n = elevation(latitude + dLat, longitude) ?: return null
        val s = elevation(latitude - dLat, longitude) ?: return null
        val e = elevation(latitude, longitude + dLon) ?: return null
        val w = elevation(latitude, longitude - dLon) ?: return null
        val gN = (n - s) / (2 * step)
        val gE = (e - w) / (2 * step)
        val g = sqrt(gN * gN + gE * gE)
        val azimuth = (Math.toDegrees(atan2(-gE, -gN)) + 360) % 360
        return Slope(Math.toDegrees(atan(g)), azimuth)
    }
}

