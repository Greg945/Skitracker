package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import kotlinx.serialization.Serializable
import kotlin.math.hypot

/**
 * Vergleicht die Strecke aus dem Tempo alle [WINDOW] s mit der Luftlinie. Manche GPS-Chips melden langsames Tempo dauerhaft zu
 * niedrig (Skateboard-Test am Redmi, 26.12.2026: rund 15 %). Kürzer als die Luftlinie kann der Weg aber nie sein. Was über die
 * Ungenauigkeit der beiden Orte hinaus fehlt, kommt dazu. Bei richtigem Tempo ändert das fast nichts: Abfahrten haben Kurven, dort
 * ist die Luftlinie ohnehin kürzer.
 */
@Serializable
class DistanceCheck {
    @Serializable private data class Anchor(val time: Time, val coordinate: GeoPoint, val accuracy: Double)

    private var anchor: Anchor? = null
    private var driven = 0.0

    /** Beginnt neu, z. B. nach einem Funkloch oder einem Ortssprung. */
    fun reset() {
        anchor = null
        driven = 0.0
    }

    /** Neuer Punkt, [step] m nach dem letzten. Gibt zurück, wie viele Meter bisher fehlen. */
    fun add(time: Time, coordinate: GeoPoint, accuracy: Double, step: Double): Double {
        val from = anchor
        if (from == null || accuracy < 0) {
            if (accuracy >= 0) restart(time, coordinate, accuracy)
            return 0.0
        }
        driven += step
        if (time - from.time < WINDOW) return 0.0
        val certain = GeoMath.distance(from.coordinate, coordinate) - ACCURACY_FACTOR * hypot(from.accuracy, accuracy)
        val missing = (certain - driven).coerceIn(0.0, driven * MAX_SHARE)
        restart(time, coordinate, accuracy)
        return missing
    }

    private fun restart(time: Time, coordinate: GeoPoint, accuracy: Double) {
        anchor = Anchor(time, coordinate, accuracy)
        driven = 0.0
    }

    companion object {
        /** Kürzer überwiegt das Zittern der Orte, länger verschwinden die Fehler in den Kurven, s. */
        const val WINDOW = 30.0
        const val ACCURACY_FACTOR = 0.75
        /** Höchstens so viel der gefahrenen Strecke kommt dazu; im Stand (Ort wandert) also nichts. */
        const val MAX_SHARE = 0.5
    }
}
