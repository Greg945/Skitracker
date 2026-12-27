package com.greg.skitracker.core.sensors

import com.greg.skitracker.core.geo.GeoMath

/** Ungefilterte Werte der „Replay-Diagnose“ (wie `SensorDebugModel.Stats` auf iOS), bewusst ohne die echte Auswertung. */
data class RawSensorStats(
    val lastLocation: LocationReading? = null,
    val lastAltitude: AltitudeReading? = null,
    val locationCount: Int = 0,
    val altitudeCount: Int = 0,
    val motionCount: Int = 0,
    val distance: Double = 0.0,
    val maxSpeed: Double = 0.0,
    val ascent: Double = 0.0,
    val descent: Double = 0.0,
    val firstTimestamp: Double? = null,
    private val lastGoodFix: LocationReading? = null,
    private val altitudeAnchor: Double? = null,
) {
    val elapsed: Double get() = if (firstTimestamp != null && lastLocation != null) lastLocation.timestamp - firstTimestamp else 0.0

    operator fun plus(event: SensorEvent): RawSensorStats = when (event) {
        is SensorEvent.Location -> plus(event.reading)
        is SensorEvent.Altitude -> plus(event.reading)
        is SensorEvent.Motion -> copy(motionCount = motionCount + 1)
        else -> this
    }

    private fun plus(r: LocationReading): RawSensorStats {
        val next = copy(locationCount = locationCount + 1, lastLocation = r, firstTimestamp = firstTimestamp ?: r.timestamp)
        if (r.horizontalAccuracy > 20) return next   // grobe Ausreißer ignorieren
        var way = distance
        lastGoodFix?.let { prev ->
            val d = GeoMath.distance(prev.coordinate, r.coordinate)
            val dt = r.timestamp - prev.timestamp
            if (dt > 0 && d / dt < 45) way += d   // > 160 km/h = Sprung
        }
        val v = r.speed
        val top = if (v != null && (r.speedAccuracy ?: 9.0) <= 1.5) maxOf(maxSpeed, v) else maxSpeed
        return next.copy(distance = way, maxSpeed = top, lastGoodFix = r)
    }

    /** Höhenmeter mit 1-m-Hysterese gegen Rauschen. */
    private fun plus(r: AltitudeReading): RawSensorStats {
        val next = copy(altitudeCount = altitudeCount + 1, lastAltitude = r)
        val delta = r.relativeAltitude - (altitudeAnchor ?: return next.copy(altitudeAnchor = r.relativeAltitude))
        return when {
            delta >= 1 -> next.copy(ascent = ascent + delta, altitudeAnchor = r.relativeAltitude)
            delta <= -1 -> next.copy(descent = descent - delta, altitudeAnchor = r.relativeAltitude)
            else -> next
        }
    }
}
