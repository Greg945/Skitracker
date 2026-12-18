package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Kennzahlen eines Skitags. */
@Serializable
data class TrackingMetrics(
    var startDate: Time? = null,
    var lastDate: Time? = null,
    /** Strecke in Bewegung, m. */
    var distance: Double = 0.0,
    /** Zeit in Bewegung, s. */
    var movingTime: Double = 0.0,
    var currentSpeed: Double = 0.0,
    var maxSpeed: Double = 0.0,
    var ascent: Double = 0.0,
    var descent: Double = 0.0,
    var currentAltitude: Double? = null,
    var maxAltitude: Double? = null,
    var minAltitude: Double? = null,
    var pointCount: Int = 0,
    var rejectedCount: Int = 0,
) {
    /** Gesamtdauer vom ersten bis zum letzten Messwert. */
    val elapsed: Double
        get() {
            val s = startDate ?: return 0.0
            val e = lastDate ?: return 0.0
            return max(0.0, e - s)
        }

    /** Durchschnitt in Bewegung, m/s. */
    val averageMovingSpeed: Double get() = if (movingTime > 0) distance / movingTime else 0.0
}

/**
 * Wertet Sensorereignisse aus. Deterministisch, synchron testbar und als Ganzes speicherbar
 * (Wiederaufnahme nach Neustart). Gegenstück zu `Core/Tracking/TrackingEngine.swift`.
 */
@Serializable
class TrackingEngine(var tuning: TrackingTuning = TrackingTuning.standard) {
    var metrics = TrackingMetrics()
        private set

    private val filter = LocationFilter()
    private val fusion = AltitudeFusion()
    private val elevation = ElevationCounter()
    private val speed = SpeedEstimator()
    private var lastPoint: TrackPoint? = null
    private var lastDopplerSpeed: Double? = null
    private var stillSince: Time? = null
    private var stillAltitude: Double? = null
    private var pendingMotion: PointMotion? = null
    private val pending = mutableListOf<TrackPoint>()

    /** Verarbeitet ein Ereignis. Gibt den neuen Punkt zurück, falls einer entstanden ist. */
    fun process(event: SensorEvent): TrackPoint? {
        if (metrics.startDate == null) metrics.startDate = event.timestamp
        metrics.lastDate = max(metrics.lastDate ?: event.timestamp, event.timestamp)

        return when (event) {
            is SensorEvent.Altitude -> {
                fusion.addBarometer(event.reading.relativeAltitude)
                updateAltitude()
                holdPointIfStill(event.timestamp)
            }
            is SensorEvent.AbsoluteAltitude -> {
                fusion.addAbsolute(event.reading, tuning)
                updateAltitude()
                null
            }
            is SensorEvent.Motion -> {
                if (event.reading.yawRate != null) {
                    pendingMotion = (pendingMotion ?: PointMotion()).adding(event.reading)
                }
                null
            }
            is SensorEvent.Activity -> null
            is SensorEvent.Location -> processLocation(event.reading)
        }
    }

    /** Holt die neuen Punkte zum Speichern ab. */
    fun drainPoints(): List<TrackPoint> {
        val out = pending.toList()
        pending.clear()
        return out
    }

    val pendingPointCount: Int get() = pending.size

    private fun processLocation(r: LocationReading): TrackPoint? {
        if (filter.accept(r, tuning) != null) {
            metrics.rejectedCount = filter.rejectedCount
            return null
        }
        fusion.addGPS(r.altitude, r.verticalAccuracy, r.timestamp, tuning)
        if (!fusion.hasBarometer) updateAltitude()

        var raw = dopplerSpeed(r)
        val last = lastPoint
        if (raw == null && last != null) {
            val dt = r.timestamp - last.timestamp
            if (dt > 0) raw = GeoMath.distance(last.coordinate, r.coordinate) / dt
        }
        speed.add(raw ?: 0.0, tuning)
        metrics.currentSpeed = speed.current
        metrics.maxSpeed = speed.maxSpeed

        val point = TrackPoint(
            timestamp = r.timestamp, coordinate = r.coordinate,
            altitude = fusion.altitude ?: r.altitude ?: 0.0,
            speed = speed.current, horizontalAccuracy = r.horizontalAccuracy,
            motion = pendingMotion,
        )
        pendingMotion = null

        // Strecke und Bewegungszeit nur in Bewegung. Mit Doppler an beiden Enden wird das Tempo integriert.
        if (last != null) {
            val dt = r.timestamp - last.timestamp
            val moving = (raw ?: 0.0) >= tuning.stationarySpeed
            if (moving && dt > 0 && dt <= tuning.maxGapForDistance) {
                val v = dopplerSpeed(r)
                val v0 = lastDopplerSpeed
                metrics.distance += if (v != null && v0 != null) (v + v0) / 2 * dt
                else GeoMath.distance(last.coordinate, r.coordinate)
                metrics.movingTime += dt
            }
        }
        lastDopplerSpeed = dopplerSpeed(r)
        lastPoint = point
        pending.add(point)
        metrics.pointCount += 1
        return point
    }

    private fun holdPointIfStill(time: Time): TrackPoint? {
        val alt = fusion.altitude ?: return null
        val ref = stillAltitude
        if (ref == null || abs(alt - ref) > HELD_POINT_MAX_ALTITUDE_CHANGE) {
            stillSince = time
            stillAltitude = alt
        }
        val last = lastPoint ?: return null
        val since = stillSince ?: return null
        if (time - last.timestamp < HELD_POINT_INTERVAL || time - since < HELD_POINT_INTERVAL) return null
        val point = TrackPoint(
            timestamp = time, coordinate = last.coordinate, altitude = alt, speed = 0.0,
            horizontalAccuracy = last.horizontalAccuracy, motion = pendingMotion,
        )
        pendingMotion = null
        lastPoint = point
        lastDopplerSpeed = null
        metrics.currentSpeed = 0.0
        pending.add(point)
        metrics.pointCount += 1
        return point
    }

    private fun dopplerSpeed(r: LocationReading): Double? {
        val v = r.speed ?: return null
        val acc = r.speedAccuracy ?: return null
        return if (v >= 0 && acc <= tuning.maxSpeedAccuracy) v else null
    }

    private fun updateAltitude() {
        val alt = fusion.altitude ?: return
        val hysteresis = if (fusion.hasBarometer) tuning.altitudeHysteresis else tuning.gpsOnlyAltitudeHysteresis
        elevation.add(alt, hysteresis)
        metrics.ascent = elevation.ascent
        metrics.descent = elevation.descent
        metrics.currentAltitude = alt
        metrics.maxAltitude = max(metrics.maxAltitude ?: alt, alt)
        metrics.minAltitude = min(metrics.minAltitude ?: alt, alt)
    }

    companion object {
        /** Nach so vielen Sekunden ohne GPS-Punkt entsteht bei ruhigem Barometer ein Stand-Punkt. */
        const val HELD_POINT_INTERVAL = 20.0
        const val HELD_POINT_MAX_ALTITUDE_CHANGE = 1.5
    }
}
