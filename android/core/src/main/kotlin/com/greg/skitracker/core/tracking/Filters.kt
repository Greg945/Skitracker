package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max

/** Verwirft unbrauchbare GPS-Punkte: schlechte Genauigkeit, Zeitsprünge rückwärts, unmögliche Sprünge. */
@Serializable
class LocationFilter {
    enum class Rejection { ACCURACY, OUT_OF_ORDER, DUPLICATE, JUMP }

    var lastAccepted: LocationReading? = null
        private set
    var rejectedCount = 0
        private set

    fun accept(r: LocationReading, tuning: TrackingTuning): Rejection? {
        val rejection = check(r, tuning)
        if (rejection == null) lastAccepted = r else rejectedCount += 1
        return rejection
    }

    private fun check(r: LocationReading, tuning: TrackingTuning): Rejection? {
        if (r.horizontalAccuracy < 0 || r.horizontalAccuracy > tuning.maxHorizontalAccuracy || !r.coordinate.isValid) {
            return Rejection.ACCURACY
        }
        val last = lastAccepted ?: return null
        val dt = r.timestamp - last.timestamp
        if (dt < 0) return Rejection.OUT_OF_ORDER
        if (dt == 0.0) return Rejection.DUPLICATE
        val d = GeoMath.distance(last.coordinate, r.coordinate)
        val slack = r.horizontalAccuracy + last.horizontalAccuracy
        if (max(0.0, d - slack) / dt > tuning.maxPlausibleSpeed) return Rejection.JUMP
        return null
    }
}

/** Zählt Höhenmeter bergauf/bergab mit Hysterese. */
@Serializable
class ElevationCounter {
    var ascent = 0.0
        private set
    var descent = 0.0
        private set
    private var anchor: Double? = null

    fun add(altitude: Double, hysteresis: Double) {
        val a = anchor
        if (a == null) {
            anchor = altitude
            return
        }
        val delta = altitude - a
        if (delta >= hysteresis) {
            ascent += delta; anchor = altitude
        } else if (delta <= -hysteresis) {
            descent -= delta; anchor = altitude
        }
    }

    /** Neuer Bezug (Wechsel Barometer ↔ GPS): Summen bleiben, der nächste Wert ist der neue Anker. */
    fun rebase() {
        anchor = null
    }
}

/** Glättet die Geschwindigkeit; Höchstgeschwindigkeit zählt erst, wenn über mehrere Punkte gehalten. */
@Serializable
class SpeedEstimator {
    var current = 0.0
        private set
    var maxSpeed = 0.0
        private set
    private val recent = mutableListOf<Double>()

    /** Ob es in dieser Aufnahme schon verlässliches Doppler-Tempo gab. */
    private var hasDoppler = false

    /**
     * [isDoppler] false: Tempo aus GPS-Positionen. Es zählt nur dann fürs Höchsttempo, wenn das Handy (noch) gar kein
     * verlässliches Tempo liefert, denn Positionsfehler sehen wie Tempospitzen aus.
     */
    fun add(rawSpeed: Double, tuning: TrackingTuning, isDoppler: Boolean = true) {
        val v = max(0.0, rawSpeed)
        current = if (current == 0.0) v else current + tuning.speedSmoothing * (v - current)
        if (isDoppler && !hasDoppler) {
            hasDoppler = true
            maxSpeed = 0.0
            recent.clear()
        }
        if (!isDoppler && hasDoppler) {
            recent.clear()
            return
        }
        recent.add(v)
        if (recent.size > tuning.maxSpeedConsecutiveSamples) recent.removeAt(0)
        if (recent.size == tuning.maxSpeedConsecutiveSamples) {
            recent.minOrNull()?.let { maxSpeed = max(maxSpeed, it) }
        }
    }

    /** Nach einer Lücke zählt der alte Wert nicht mehr für die Glättung. */
    fun restartSmoothing() { current = 0.0 }

    fun resetCurrent() {
        current = 0.0
        recent.clear()
    }
}
