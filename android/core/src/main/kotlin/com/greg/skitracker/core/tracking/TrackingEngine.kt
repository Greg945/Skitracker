package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.domain.GeoPoint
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
    /** Woher die Höhe gerade kommt und die letzte Steigung k Barometer/GPS. */
    var altitudeSource: AltitudeSource? = null,
    var barometerSlope: Double? = null,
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
    /** Mindestabstand der GPS-Punkte laut Akku-Steuerung (Lift, Pause), m: So selten kommen sie auch bei gutem Signal. */
    var gpsDistanceFilter: Double? = null
    /** Verwirft unmögliche Tempo-Sprünge. */
    private val speedGate = SpeedGate()
    /** Wie viele unmögliche Tempo-Sprünge nicht gezählt wurden. */
    val rejectedSpeedCount: Int get() = speedGate.rejectedCount + dopplerCheck.rejectedCount
    /** Verwirft Tempo, das nicht zum Weg zwischen den Orten passt. */
    private val dopplerCheck = DopplerCheck()

    private val filter = LocationFilter()
    /** Höhe ([VerticalEstimator]). */
    private var vertical: VerticalEstimator? = null
    /** Stand von `vertical.modeChanges`, für den der Höhenmeter-Zähler gilt. */
    private var elevationModeChanges: Int? = null
    /** Gemeldete Genauigkeit der letzten GPS-Höhe, m. */
    private var lastVerticalAccuracy: Double? = null
    private val elevation = ElevationCounter()
    private val speed = SpeedEstimator()
    private var lastPoint: TrackPoint? = null
    private var lastDopplerSpeed: Double? = null
    private val distanceCheck = DistanceCheck()
    /** Positionen der letzten `positionSpeedWindow` Sekunden, für das Tempo ohne Doppler. */
    private val recentPositions = mutableListOf<TimedPosition>()
    /** Ob höchster und tiefster Punkt schon aus einer eingeschwungenen Höhe stammen. */
    private var extremesSettled = false
    private var stillSince: Time? = null
    private var stillAltitude: Double? = null
    private var pendingMotion: PointMotion? = null
    /** Spitzen der Drehrate seit dem letzten Punkt; die Kurvenlage entsteht mit dem Tempo zu diesen Zeitpunkten. */
    private var pendingYaw: MutableList<YawPeak>? = null
    /** Letztes ungeglättetes Tempo (Doppler, sonst Strecke/Zeit) mit Zeit. */
    private var lastRawSpeed: TimedSpeed? = null
    /** Verhältnis Bahn-/Handy-Drehrate je fusionierter Abfahrt des Tages. */
    private var bodyTurnRatios: MutableList<Double>? = null
    private val pending = mutableListOf<TrackPoint>()

    @Serializable data class YawPeak(val time: Time, val yawRate: Double, val meanYawRate: Double? = null)
    @Serializable data class TimedSpeed(val time: Time, val speed: Double)
    @Serializable data class TimedPosition(val time: Time, val coordinate: GeoPoint)

    /** Faktor für die Drehrate des Handys in der Live-Kurvenlage: Median der Abfahrten des Tages, begrenzt; 1 ohne Fusion. */
    val bodyTurnRatio: Double
        get() {
            val r = bodyTurnRatios
            if (r.isNullOrEmpty()) return tuning.motion.minBodyTurnRatio
            val s = r.sorted()
            val median = if (s.size % 2 == 1) s[s.size / 2] else (s[s.size / 2 - 1] + s[s.size / 2]) / 2
            return min(max(median, tuning.motion.minBodyTurnRatio), tuning.motion.maxBodyTurnRatio)
        }

    /** Neue Schätzung aus einer fusionierten Abfahrt; gilt ab dem nächsten Punkt. */
    fun addBodyTurnRatio(ratio: Double) {
        if (!ratio.isFinite() || ratio <= 0) return
        (bodyTurnRatios ?: mutableListOf<Double>().also { bodyTurnRatios = it }).add(ratio)
    }

    /** Aktueller Stand der Höhenschätzung (für Diagnose und Tests). */
    val verticalEstimator: VerticalEstimator get() = vertical ?: VerticalEstimator()

    /** Verarbeitet ein Ereignis. Gibt den neuen Punkt zurück, falls einer entstanden ist. */
    fun process(event: SensorEvent): TrackPoint? {
        if (metrics.startDate == null) metrics.startDate = event.timestamp
        metrics.lastDate = max(metrics.lastDate ?: event.timestamp, event.timestamp)

        if (event !is SensorEvent.Location) limitStaleSpeed(event.timestamp)
        return when (event) {
            is SensorEvent.Altitude -> {
                updateVertical { it.addBarometer(event.reading.relativeAltitude, event.timestamp, tuning.vertical) }
                holdPointIfStill(event.timestamp)
            }
            is SensorEvent.AbsoluteAltitude -> {
                val r = event.reading
                // beruht auf demselben Barometer
                if (tuning.vertical.usesBarometer) updateVertical { it.addAbsolute(r.altitude, r.accuracy, r.timestamp, tuning.maxAbsoluteAltitudeAccuracy) }
                null
            }
            is SensorEvent.Motion -> {
                val m = event.reading
                val yaw = m.yawRate
                if (yaw != null) {
                    pendingMotion = (pendingMotion ?: PointMotion()).adding(m)
                    (pendingYaw ?: mutableListOf<YawPeak>().also { pendingYaw = it }).add(YawPeak(m.peakYawTime, yaw, m.meanYawRate))
                }
                null
            }
            is SensorEvent.Activity, is SensorEvent.Imu -> null
            is SensorEvent.Location -> processLocation(event.reading)
        }
    }

    /** Nach einem Neustart der App während der Aufnahme: Das Barometer beginnt wieder bei 0. */
    fun barometerRestarted() {
        vertical?.restartBarometer()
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
        if (r.altitude != null) lastVerticalAccuracy = r.verticalAccuracy
        updateVertical { it.addGPS(r.altitude, r.verticalAccuracy, r.speed?.takeIf { v -> v >= 0 }, r.timestamp, tuning.vertical) }
        val estimator = vertical ?: VerticalEstimator()

        val doppler = checkedDopplerSpeed(r)
        val last = lastPoint
        // Nach einem bestätigten Sprung verbindet nichts den alten mit dem neuen Ort: weder Tempo noch Strecke.
        val jumped = filter.movedAfterJump
        if (jumped) recentPositions.clear()
        recentPositions.removeAll { r.timestamp - it.time > tuning.positionSpeedWindow }
        val raw = doppler ?: if (jumped) speed.current else positionSpeed(r)
        recentPositions.add(TimedPosition(r.timestamp, r.coordinate))
        if (last != null && r.timestamp - last.timestamp > tuning.maxSpeedCheckGap) speed.restartSmoothing()
        speed.add(raw ?: 0.0, if (doppler == null) tuning.positionSpeedAccuracy else r.speedAccuracy ?: tuning.positionSpeedAccuracy,
            r.timestamp, tuning, isDoppler = doppler != null)
        metrics.currentSpeed = speed.current
        metrics.maxSpeed = speed.maxSpeed

        val current = TimedSpeed(r.timestamp, raw ?: 0.0)
        val point = TrackPoint(
            timestamp = r.timestamp, coordinate = r.coordinate,
            altitude = estimator.altitude ?: r.altitude ?: 0.0,
            speed = speed.current, horizontalAccuracy = r.horizontalAccuracy,
            motion = resolveMotion(current),
            altitudeSource = estimator.mode,
            gpsAltitude = r.altitude,
            gpsVerticalAccuracy = if (r.altitude == null) null else r.verticalAccuracy,
        )
        lastRawSpeed = current

        // Strecke und Bewegungszeit nur in Bewegung. Mit Doppler an beiden Enden wird das Tempo integriert.
        val before = metrics.distance
        if (last != null) {
            val dt = r.timestamp - last.timestamp
            if (jumped || dt > GapDistance.SHORT_STEP) distanceCheck.reset()
            val moving = (raw ?: 0.0) >= tuning.stationarySpeed
            val straight = GeoMath.distance(last.coordinate, r.coordinate)
            if (moving && dt > 0 && dt <= tuning.maxGapForDistance) {
                val v0 = lastDopplerSpeed
                val driven = when {
                    doppler != null && v0 != null -> (doppler + v0) / 2 * dt
                    doppler == null && raw != null -> raw * dt
                    else -> null
                }
                metrics.distance += when {
                    driven != null -> if (jumped) driven else GapDistance.limited(driven, straight, dt)
                    jumped -> 0.0
                    else -> straight
                }
                metrics.movingTime += dt
            } else if (moving && dt > 0 && !jumped) {
                val way = GapDistance.afterLongGap(straight, dt)
                metrics.movingTime += GapDistance.movingTime(way, dt, metrics.averageMovingSpeed)
                metrics.distance += way
            }
        }
        metrics.distance += distanceCheck.add(r.timestamp, r.coordinate, r.horizontalAccuracy, metrics.distance - before)
        lastDopplerSpeed = doppler
        lastPoint = point
        pending.add(point)
        metrics.pointCount += 1
        return point
    }

    private fun holdPointIfStill(time: Time): TrackPoint? {
        val v = vertical ?: return null
        val alt = v.altitude ?: return null
        // Ohne GPS steht auch die GPS-Höhe still, z. B. im Funkloch mitten im Lift. Nur ein Fix, der selbst schon
        // stand, belegt dann eine Pause; sonst zerteilen die Stand-Punkte den Lift.
        if (v.mode == AltitudeSource.GPS && v.isMoving) return null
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
            horizontalAccuracy = last.horizontalAccuracy,
            motion = resolveMotion(TimedSpeed(time, 0.0)),
            altitudeSource = vertical?.mode,
        )
        lastRawSpeed = TimedSpeed(time, 0.0)
        lastPoint = point
        lastDopplerSpeed = null
        metrics.currentSpeed = 0.0
        pending.add(point)
        metrics.pointCount += 1
        return point
    }

    /** Tempo aus den Positionen über bis zu `positionSpeedWindow` Sekunden, bei selteneren Fixes seit dem letzten Punkt. */
    private fun positionSpeed(r: LocationReading): Double? {
        val from = recentPositions.firstOrNull() ?: lastPoint?.let { TimedPosition(it.timestamp, it.coordinate) } ?: return null
        val dt = r.timestamp - from.time
        return if (dt > 0) GeoMath.distance(from.coordinate, r.coordinate) / dt else null
    }

    private fun checkedDopplerSpeed(r: LocationReading): Double? {
        val v = dopplerSpeed(r) ?: return null
        if (filter.movedAfterJump) dopplerCheck.reset()
        if (!dopplerCheck.accepts(DopplerCheck.Sample(r.timestamp, r.coordinate, r.horizontalAccuracy, v), tuning)) return null
        return if (speedGate.accepts(SpeedGate.Sample(r.timestamp, v, r.speedAccuracy ?: 0.0), tuning)) v else null
    }

    /** Ohne neue GPS-Punkte (Signal weg) sinkt das angezeigte Tempo, statt stehen zu bleiben. */
    private fun limitStaleSpeed(time: Time) {
        if (metrics.currentSpeed <= 0) return
        val last = filter.lastAccepted ?: return
        val age = time - last.timestamp
        if (age <= tuning.speedHoldTime) return
        val limit = (tuning.speedHoldDistance + 1.5 * (gpsDistanceFilter ?: 0.0)) / age
        metrics.currentSpeed = min(metrics.currentSpeed, if (limit < tuning.stationarySpeed) 0.0 else limit)
    }

    private fun dopplerSpeed(r: LocationReading): Double? {
        val v = r.speed ?: return null
        val acc = r.speedAccuracy ?: return null
        return if (v >= 0 && acc <= tuning.maxSpeedAccuracy) v else null
    }

    /** Bewegungswerte für den neuen Punkt: Kurvenlage je Spitze mit dem Tempo genau zu deren Zeitpunkt, die stärkste zählt. */
    private fun resolveMotion(current: TimedSpeed): PointMotion? {
        val motion = pendingMotion
        val peaks = pendingYaw.orEmpty()
        pendingMotion = null
        pendingYaw = null
        if (motion == null) return null
        val previous = lastRawSpeed ?: current
        val ratio = bodyTurnRatio
        var best: Pair<Double, Double?>? = null
        var meanSum = 0.0
        var meanCount = 0
        for (peak in peaks) {
            val v = interpolate(previous, current, peak.time)
            val l = PointMotion.lean(v, peak.yawRate * ratio, tuning.motion)
            if (l != null && abs(l.first) > abs(best?.first ?: 0.0)) best = l
            peak.meanYawRate?.let { meanSum += it; meanCount++ }
        }
        return motion.copy(lean = best?.first, radius = best?.second, meanYawRate = if (meanCount > 0) meanSum / meanCount else null)
    }

    private fun updateVertical(change: (VerticalEstimator) -> Unit) {
        val v = vertical ?: VerticalEstimator().also { vertical = it }
        change(v)
        updateAltitude()
    }

    private fun updateAltitude() {
        val v = vertical ?: return
        val alt = v.altitude ?: return
        metrics.altitudeSource = v.mode
        metrics.barometerSlope = v.lastCheck?.slope
        // Höhenmeter aus dem Verlauf des aktiven Modus: Versatzkorrekturen und Übergänge zählen so nicht mit.
        if (v.modeChanges != (elevationModeChanges ?: 0)) {
            elevation.rebase()
            elevationModeChanges = v.modeChanges
        }
        // Im GPS-Modus im Stand nicht zählen: Die GPS-Höhe wandert, in langen Pausen kämen Hunderte Meter zusammen.
        // Echte Änderungen gehen nicht verloren, sie zählen beim nächsten Fix in Bewegung.
        if (v.mode != AltitudeSource.GPS || v.isMoving) v.trendHeight(v.lastTime ?: 0.0)?.let { trend ->
            val hysteresis = if (v.mode == AltitudeSource.GPS) max(tuning.vertical.gpsHysteresis(lastVerticalAccuracy), tuning.altitudeHysteresis) else tuning.altitudeHysteresis
            elevation.add(trend, hysteresis)
        }
        metrics.ascent = elevation.ascent
        metrics.descent = elevation.descent
        metrics.currentAltitude = alt
        // Bis die Höhe steht, kann ein einzelner schlechter Startwert weit danebenliegen: Er bleibt nur vorläufig stehen.
        if (v.isSettled && !extremesSettled) {
            extremesSettled = true
            metrics.maxAltitude = alt
            metrics.minAltitude = alt
        } else if (v.isSettled || !extremesSettled) {
            metrics.maxAltitude = max(metrics.maxAltitude ?: alt, alt)
            metrics.minAltitude = min(metrics.minAltitude ?: alt, alt)
        }
    }

    companion object {
        fun interpolate(a: TimedSpeed, b: TimedSpeed, t: Time): Double {
            val span = b.time - a.time
            if (span <= 0) return b.speed
            val f = min(max((t - a.time) / span, 0.0), 1.0)
            return a.speed + (b.speed - a.speed) * f
        }

        /** Nach so vielen Sekunden ohne GPS-Punkt entsteht bei ruhigem Barometer ein Stand-Punkt. */
        const val HELD_POINT_INTERVAL = 20.0
        const val HELD_POINT_MAX_ALTITUDE_CHANGE = 1.5
    }
}
