package com.greg.skitracker.core.sensors

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.tracking.VerticalEstimator
import com.greg.skitracker.core.tracking.VerticalTuning
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Ein Vektor im Gerätekoordinatensystem. */
data class Vector3(val x: Double, val y: Double, val z: Double) {
    val length: Double get() = sqrt(x * x + y * y + z * z)
    fun dot(o: Vector3) = x * o.x + y * o.y + z * o.z
    operator fun plus(o: Vector3) = Vector3(x + o.x, y + o.y, z + o.z)
    operator fun times(f: Double) = Vector3(x * f, y * f, z * f)
    operator fun minus(o: Vector3) = Vector3(x - o.x, y - o.y, z - o.z)
    operator fun unaryMinus() = Vector3(-x, -y, -z)
    fun cross(o: Vector3) = Vector3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)

    companion object {
        val ZERO = Vector3(0.0, 0.0, 0.0)
    }
}

/**
 * Eine Messung der Bewegungssensoren, Einheiten wie `CMDeviceMotion`:
 * Beschleunigung und Schwerkraft in g, Drehrate in rad/s. Android liefert m/s² → durch 9,81 teilen.
 */
data class MotionSample(
    /** Sekunden, beliebiger Nullpunkt. */
    val time: Double,
    /** Beschleunigung ohne Schwerkraft, g. */
    val userAcceleration: Vector3,
    /** Schwerkraft im Gerätesystem, g (zeigt nach unten). */
    val gravity: Vector3,
    /** Drehrate, rad/s (Rechte-Hand-Regel). */
    val rotationRate: Vector3,
)

/** Schwellwerte der Technik-Erkennung aus den Bewegungssensoren. Teil von `TrackingTuning`. */
@Serializable
data class MotionTuning(
    val yawSmoothing: Double = 0.3,
    val turnYawRate: Double = 0.35,
    val gSmoothing: Double = 0.15,
    /** Sprünge ([JumpDetector]): Der Median der Gesamtbeschleunigung (g) über [jumpMedianWindow] (s) liegt in der Luft unter [lightG],
     *  im Mittel unter [flightMeanG] und mindestens einmal unter [flightLowestG]. */
    val lightG: Double = 0.6,
    val flightMeanG: Double = 0.45,
    val flightLowestG: Double = 0.35,
    val jumpMedianWindow: Double = 0.105,
    /** Die Landung bestätigt den Sprung: so viel g innerhalb von [landingWindow] (s). */
    val landingG: Double = 1.4,
    val landingWindow: Double = 0.4,
    /** Längere Lücken zwischen zwei Messungen (s) brechen einen Flug ab. */
    val jumpMaxSampleGap: Double = 0.2,
    /** Ein Sprung braucht so viel Flugzeit (s); kürzer = Bodenwelle oder Laufschritt (gemessen bis 0,24 s). */
    val minAirtime: Double = 0.25,
    val maxAirtime: Double = 4.0,
    /** Aufkantwinkel nur ab diesem Tempo schätzen, m/s. */
    val minLeanSpeed: Double = 4.0,
    /** Ab diesem Winkel (Grad) gilt eine Kurve als geschnitten (Carving). */
    val carvingLean: Double = 35.0,
    /** Kleinster Winkel, der als Kurve zählt, Grad. */
    val minTurnLean: Double = 8.0,
    /** Kurvenradius r = v/|ω| nur in diesem Bereich (m); außerhalb ist er Rauschen oder Geradeausfahrt. */
    val minRadius: Double = 3.0,
    val maxRadius: Double = 200.0,
    /**
     * Live-Kurvenlage: Drehrate des Handys × Verhältnis Bahn/Handy (aus fusionierten Abfahrten des Tages),
     * weil der Oberkörper die Kurven nur teilweise mitdreht. Startwert 1 (ohne Fusion), begrenzt auf diesen Bereich.
     */
    val minBodyTurnRatio: Double = 1.0,
    val maxBodyTurnRatio: Double = 4.0,
) {
    companion object {
        val standard = MotionTuning()
    }
}

/** Zusammenfassung eines Zeitraums ohne Zeitstempel. */
data class MotionFeatures(
    val peakAcceleration: Double,
    val vibration: Double,
    val rotation: Double,
    val sampleCount: Int,
    val yawRate: Double,
    val turnSwitches: Int,
    val maxG: Double,
    val minG: Double,
    val airtime: Double,
    /** Mittlere Drehrate um die Senkrechte, rad/s; Winkel in diesem Zeitraum, rad. */
    val meanYawRate: Double = 0.0,
    val yawAngle: Double = 0.0,
    /** Wie lange (s) vor dem Ende des Zeitraums die stärkste Drehrate lag. */
    val peakAge: Double = 0.0,
)

/**
 * Verdichtet Bewegungssensor-Messungen (25 Hz) zu einer Zusammenfassung pro Sekunde.
 * Gegenstück zu `MotionFeatureExtractor` in `Core/Sensors/MotionFeatures.swift`.
 */
class MotionFeatureExtractor(
    tuning: MotionTuning = MotionTuning.standard,
    var window: Double = 1.0,
) {
    var tuning: MotionTuning = tuning
        set(value) { if (value != field) { field = value; jumps = JumpDetector(value) } }
    private var jumps = JumpDetector(tuning)
    private var start: Double? = null
    private var lastTime: Double? = null
    private var peak = 0.0
    private var sumAcc = 0.0
    private var sumRot = 0.0
    private var count = 0
    private var yaw = 0.0
    private var peakYaw = 0.0
    private var peakYawTime: Double? = null
    private var yawAngle = 0.0
    private var side = 0
    private var switches = 0
    private var g: Double? = null
    private var maxG = 0.0
    private var minG = Double.POSITIVE_INFINITY
    private var airtime = 0.0

    /** Nimmt eine Messung auf; gibt nach Ablauf eines Zeitraums dessen Zusammenfassung zurück. */
    fun add(s: MotionSample): MotionFeatures? {
        val dt = lastTime?.let { min(max(s.time - it, 0.0), 0.2) } ?: 0.0
        lastTime = s.time
        if (start == null) start = s.time

        val acc = s.userAcceleration.length
        peak = max(peak, acc)
        sumAcc += acc * acc
        val rot = s.rotationRate.length
        sumRot += rot * rot
        count += 1

        val gLen = s.gravity.length
        val rawYaw = if (gLen > 0.5) -s.rotationRate.dot(s.gravity) / gLen else 0.0
        yaw += (rawYaw - yaw) * alpha(dt, tuning.yawSmoothing)
        yawAngle += rawYaw * dt
        if (abs(yaw) > abs(peakYaw)) { peakYaw = yaw; peakYawTime = s.time }
        if (yaw > tuning.turnYawRate && side != 1) {
            if (side == -1) switches += 1
            side = 1
        } else if (yaw < -tuning.turnYawRate && side != -1) {
            if (side == 1) switches += 1
            side = -1
        }

        val total = (s.gravity + s.userAcceleration).length
        val smoothG = g?.let { it + (total - it) * alpha(dt, tuning.gSmoothing) } ?: total
        g = smoothG
        maxG = max(maxG, smoothG)
        minG = min(minG, total)
        jumps.add(s.time, total)?.let { airtime = max(airtime, it) }

        val st = start ?: return null
        if (s.time - st < window) return null
        val n = count.toDouble()
        val span = max(s.time - st, 1e-3)
        val out = MotionFeatures(
            peakAcceleration = peak, vibration = sqrt(sumAcc / n), rotation = sqrt(sumRot / n),
            sampleCount = count, yawRate = peakYaw, turnSwitches = switches, maxG = maxG,
            minG = if (minG.isFinite()) minG else 1.0, airtime = airtime,
            meanYawRate = yawAngle / span, yawAngle = yawAngle, peakAge = s.time - (peakYawTime ?: s.time),
        )
        start = null
        peak = 0.0; sumAcc = 0.0; sumRot = 0.0; count = 0
        peakYaw = 0.0; peakYawTime = null; yawAngle = 0.0; switches = 0; maxG = 0.0; minG = Double.POSITIVE_INFINITY; airtime = 0.0
        return out
    }

    private fun alpha(dt: Double, tau: Double) = if (tau > 0) min(1.0, dt / tau) else 1.0
}

/** Letzte Rohwerte aller Sensoren mit Zählern und Raten, für die Entwickler-Ansicht. */
data class SensorSnapshot(
    var location: LocationReading? = null,
    var altitude: AltitudeReading? = null,
    var activity: ActivityReading? = null,
    var absoluteAltitude: AbsoluteAltitudeReading? = null,
    var motion: MotionReading? = null,
    var locationCount: Int = 0,
    var altitudeCount: Int = 0,
    var activityCount: Int = 0,
    var absoluteAltitudeCount: Int = 0,
    var motionCount: Int = 0,
    /** IMU-Rohmessungen (nur wenn der Plan sie speichert). */
    var imuSampleCount: Int = 0,
    var maxPeakAcceleration: Double = 0.0,
    var firstEvent: Time? = null,
    var lastEvent: Time? = null,
    var locationInterval: Double? = null,
    var altitudeInterval: Double? = null,
    /** Steigrate laut Barometer, m/s, geglättet. */
    var verticalSpeed: Double? = null,
    var activitySince: Time? = null,
    /** Höhenschätzung mit Barometer-Prüfung (Modus, Steigung k), wie in der Engine. */
    var vertical: VerticalEstimator = VerticalEstimator(),
    var verticalTuning: VerticalTuning = VerticalTuning.standard,
) {
    /** Kopie für die Anzeige (der Höhenschätzer wird mitkopiert). */
    fun snapshot(): SensorSnapshot = copy(vertical = vertical.copy())

    val eventCount get() = locationCount + altitudeCount + activityCount + absoluteAltitudeCount + motionCount

    val locationAge: Double?
        get() {
            val t = location?.timestamp ?: return null
            val last = lastEvent ?: return null
            return max(0.0, last - t)
        }

    val altitudeAge: Double?
        get() {
            val t = altitude?.timestamp ?: return null
            val last = lastEvent ?: return null
            return max(0.0, last - t)
        }

    fun record(event: SensorEvent) {
        val time = event.timestamp
        if (firstEvent == null) firstEvent = time
        if (lastEvent?.let { time > it } != false) lastEvent = time
        when (event) {
            is SensorEvent.Location -> {
                val r = event.reading
                locationCount += 1
                location?.let { prev ->
                    val dt = r.timestamp - prev.timestamp
                    if (dt > 0) locationInterval = blend(locationInterval, dt)
                }
                location = r
                vertical.addGPS(r.altitude, r.verticalAccuracy, r.speed?.takeIf { it >= 0 }, r.timestamp, verticalTuning)
            }
            is SensorEvent.Altitude -> {
                val r = event.reading
                vertical.addBarometer(r.relativeAltitude, r.timestamp, verticalTuning)
                altitudeCount += 1
                altitude?.let { prev ->
                    val dt = r.timestamp - prev.timestamp
                    if (dt > 0) {
                        altitudeInterval = blend(altitudeInterval, dt)
                        verticalSpeed = blend(verticalSpeed, (r.relativeAltitude - prev.relativeAltitude) / dt)
                    }
                }
                altitude = r
            }
            is SensorEvent.Activity -> {
                val r = event.reading
                activityCount += 1
                if (activity?.kind != r.kind) activitySince = r.since ?: r.timestamp
                activity = r
            }
            is SensorEvent.AbsoluteAltitude -> {
                absoluteAltitudeCount += 1
                absoluteAltitude = event.reading
            }
            is SensorEvent.Motion -> {
                motionCount += 1
                maxPeakAcceleration = max(maxPeakAcceleration, event.reading.peakAcceleration)
                motion = event.reading
            }
            is SensorEvent.Imu -> imuSampleCount += event.batch.samples.size
        }
    }

    companion object {
        const val SMOOTHING = 0.25

        fun rate(interval: Double?): Double? = if (interval != null && interval > 0) 1 / interval else null

        private fun blend(old: Double?, new: Double): Double? {
            if (!new.isFinite()) return old
            if (old == null) return new
            return old + SMOOTHING * (new - old)
        }
    }
}
