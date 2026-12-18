package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.AbsoluteAltitudeReading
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

/**
 * Fusioniert Barometer (genau, relativ, driftend) mit einer absoluten Höhe (absolute Barometerhöhe oder GPS).
 * Gegenstück zu `AltitudeFusion` in `Core/Tracking/Filters.swift`.
 */
@Serializable
class AltitudeFusion {
    /** Absolute Höhe = Barometer relativ + offset. */
    var offset: Double? = null
        private set
    var lastBarometer: Double? = null
        private set
    var gpsOnlyEstimate: Double? = null
        private set
    var hasBarometer = false
        private set
    var lastAbsoluteTime: Time? = null
        private set
    var offsetFromAbsolute: Boolean? = null
        private set

    val altitude: Double?
        get() {
            val rel = lastBarometer
            val off = offset
            if (hasBarometer && rel != null && off != null) return rel + off
            return gpsOnlyEstimate
        }

    fun addBarometer(relative: Double) {
        hasBarometer = true
        lastBarometer = relative
        if (offset == null) gpsOnlyEstimate?.let { offset = it - relative }
    }

    fun addAbsolute(r: AbsoluteAltitudeReading, tuning: TrackingTuning) {
        if (r.accuracy < 0 || r.accuracy > tuning.maxAbsoluteAltitudeAccuracy || !r.altitude.isFinite()) return
        val first = lastAbsoluteTime == null
        lastAbsoluteTime = r.timestamp
        val gain = tuning.absoluteAltitudeCorrectionGain
        val current = gpsOnlyEstimate
        gpsOnlyEstimate = if (current != null && !first) current + gain * 4 * (r.altitude - current) else r.altitude
        val rel = lastBarometer
        if (!hasBarometer || rel == null) return
        val target = r.altitude - rel
        val off = offset
        if (off != null && offsetFromAbsolute == true) {
            offset = off + gain * (target - off)
        } else {
            offset = target
            offsetFromAbsolute = true
        }
    }

    fun addGPS(altitude: Double?, verticalAccuracy: Double?, time: Time, tuning: TrackingTuning) {
        if (altitude == null) return
        lastAbsoluteTime?.let { if (abs(time - it) <= tuning.absoluteAltitudeHold) return }
        val reliable = (verticalAccuracy ?: Double.POSITIVE_INFINITY) <= tuning.maxVerticalAccuracy
        val current = gpsOnlyEstimate
        if (current != null) {
            if (reliable) gpsOnlyEstimate = current + 0.2 * (altitude - current)
        } else {
            gpsOnlyEstimate = altitude
        }
        val rel = lastBarometer
        if (!hasBarometer || rel == null) return
        val target = altitude - rel
        val off = offset
        if (off != null) {
            if (reliable) offset = off + tuning.altitudeGPSCorrectionGain * (target - off)
        } else {
            offset = target
        }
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
}

/** Glättet die Geschwindigkeit; Höchstgeschwindigkeit zählt erst, wenn über mehrere Punkte gehalten. */
@Serializable
class SpeedEstimator {
    var current = 0.0
        private set
    var maxSpeed = 0.0
        private set
    private val recent = mutableListOf<Double>()

    fun add(rawSpeed: Double, tuning: TrackingTuning) {
        val v = max(0.0, rawSpeed)
        current = if (current == 0.0) v else current + tuning.speedSmoothing * (v - current)
        recent.add(v)
        if (recent.size > tuning.maxSpeedConsecutiveSamples) recent.removeAt(0)
        if (recent.size == tuning.maxSpeedConsecutiveSamples) {
            recent.minOrNull()?.let { maxSpeed = max(maxSpeed, it) }
        }
    }

    fun resetCurrent() {
        current = 0.0
        recent.clear()
    }
}
