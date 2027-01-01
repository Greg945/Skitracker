package com.greg.skitracker.core.geo

import kotlin.math.abs
import kotlin.math.atan2

/** Blickrichtung aus der Lage des Handys. */
object Compass {
    /**
     * Grad ab magnetisch Nord (0 bis 360). [rotation]: 3×3-Matrix Handy → Welt (Osten, Norden, oben) wie von `SensorManager`.
     * [quarterTurns]: `Display.rotation` (0 bis 3). Flach zählt die Oberkante des Bildschirms, aufrecht gehalten die Richtung der
     * Kamera hinten, dazwischen beides zusammen: So springt die Richtung beim Aufstellen nicht.
     */
    fun heading(rotation: FloatArray, quarterTurns: Int = 0): Double {
        val column = if (quarterTurns % 2 == 0) 1 else 0
        val sign = if (quarterTurns >= 2) -1 else 1
        val east = sign * rotation[column].toDouble() - rotation[2]
        val north = sign * rotation[3 + column].toDouble() - rotation[5]
        return normalized(atan2(east, north) * 180 / Math.PI)
    }

    fun normalized(degrees: Double): Double = ((degrees % 360) + 360) % 360

    /** Kleinster Winkel zwischen zwei Richtungen, Grad. */
    fun difference(a: Double, b: Double): Double = abs((normalized(a - b) + 180) % 360 - 180)
}
