package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.LocalFrame
import com.greg.skitracker.core.sensors.AltitudeReading
import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.ImuSample
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.Quaternion
import com.greg.skitracker.core.sensors.QuaternionConvention
import com.greg.skitracker.core.sensors.Vector3
import com.greg.skitracker.core.tracking.BaroCheck
import com.greg.skitracker.core.tracking.VerticalReanalysis
import com.greg.skitracker.core.tracking.VerticalTuning
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

/**
 * Schwellwerte und Rauschwerte der Fusion (wie `FusionTuning` in `FusionTypes.swift`). Teil von `TrackingTuning`.
 * DEVICE-VERIFY: Rauschwerte mit echten Abfahrten nachjustieren.
 */
@Serializable
data class FusionTuning(
    val attitudeSource: AttitudeSource = AttitudeSource.APPLE,
    /** Rauschdichten (inkl. Vibration) */
    val accNoise: Double = 0.1,
    val gyroNoise: Double = 0.005,
    val accBiasWalk: Double = 1e-3,
    val gyroBiasWalk: Double = 2e-5,
    /** Anfangsunsicherheiten */
    val initRollPitchDeg: Double = 2.0,
    val initYawDeg: Double = 20.0,
    val initVelocity: Double = 0.1,
    val initStandstillWithin: Double = 2.0,
    val initGpsMaxGap: Double = 3.0,
    val initSpeedChange: Double = 2.0,
    val initVerticalVelocity: Double = 1.0,
    val initVelocityUnknown: Double = 10.0,
    val initAccBias: Double = 0.15,
    /** Bei Lage aus dem Lagesensor modelliert der Gyro-Bias nur dessen langsame Drift: klein. */
    val initGyroBiasApple: Double = 0.002,
    val initGyroBiasGyro: Double = 0.02,
    /** GPS: σ = Genauigkeit × Faktor */
    val gpsPositionScale: Double = 1.0,
    val gpsUseVelocity: Boolean = true,
    val defaultSpeedAccuracy: Double = 0.5,
    val defaultCourseAccuracyDeg: Double = 15.0,
    val minCrossTrackSigma: Double = 0.3,
    val slowSpeed: Double = 1.0,
    /** Nach so vielen abgelehnten Messungen gleicher Art in Folge trotzdem annehmen. */
    val maxConsecutiveRejects: Int = 5,
    val baroSigma: Double = 0.25,
    val baroBiasWalk: Double = 0.02,
    val initBaroBias: Double = 5.0,
    val zuptSigma: Double = 0.03,
    val zaruSigma: Double = 0.003,
    val zuptRate: Double = 5.0,
    val zuptMaxGpsSpeed: Double = 1.0,
    val staticWindow: Double = 0.5,
    val staticAccStd: Double = 0.2,
    val staticGyroMax: Double = 0.12,
    val staticMinDuration: Double = 0.5,
    val nodeRate: Double = 5.0,
    val yawHypotheses: Int = 12,
    val yawWindowAfterMotion: Double = 45.0,
    val yawMotionSpeed: Double = 2.0,
    /** Score-Abstand bester/zweitbester Hypothese, darunter „Lage unsicher“. */
    val yawUncertainGap: Double = 4.0,
    val outputRate: Double = 25.0,
    val bodySpeedWindow: Double = 2.0,
    /** Rand um die Abfahrt (Stillstand, Initialisierung), s */
    val margin: Double = 20.0,
    /** Umstecken: Schwerkraftrichtung im Gerät dreht sich dauerhaft um mehr als das … */
    val repositionAngleDeg: Double = 30.0,
    /** … für mindestens so lange */
    val repositionDuration: Double = 3.0,
    val minSegmentDuration: Double = 20.0,
    val carrySigmaHeight: Double = 0.5,
    val carrySigmaBaroBias: Double = 0.5,
    val carrySigmaVelocity: Double = 0.5,
    val initHeightWindow: Double = 10.0,
    /** Geländemodell auf der Abfahrt: Handy so hoch über dem Boden (m), σ = Basis + Faktor · tan(Neigung) */
    val groundClearance: Double = 1.0,
    val groundSigma: Double = 3.0,
    val groundSigmaSlope: Double = 3.0,
) {
    /** Woher die Drehung zwischen zwei Messungen kommt. */
    @Serializable
    enum class AttitudeSource {
        /** aus der Lage-Quaternion des Systems (auf iOS Apples, auf Android der Game-Rotation-Vector) */
        @SerialName("apple") APPLE,

        /** aus dem Gyroskop, trapezförmig integriert */
        @SerialName("gyro") GYRO,
    }

    companion object {
        val standard = FusionTuning()
    }
}

/**
 * Eingabe der Fusion für eine Abfahrt: GPS, Barometer und IMU auf einer gemeinsamen Zeitachse
 * (Sekunden ab [startDate]) und im lokalen ENU-System ([frame]).
 */
data class FusionInput(
    val frame: LocalFrame,
    val startDate: Time,
    val gnss: List<Gnss>,
    val baro: List<Baro>,
    val imu: List<Imu>,
    /** Erkannte Richtung der Lage-Quaternion. */
    val convention: QuaternionConvention,
    val ground: List<Ground> = emptyList(),
) {
    data class Gnss(
        val t: Double,
        val position: Vector3,
        val sigma: Vector3,
        /** horizontale Geschwindigkeit (Ost, Nord) */
        val vEast: Double = 0.0,
        val vNorth: Double = 0.0,
        /** ihre Kovarianz (xx, xy, yy) */
        val covXX: Double = 1.0,
        val covXY: Double = 0.0,
        val covYY: Double = 1.0,
        val hasVelocity: Boolean = false,
        val speed: Double? = null,
        /** vertikale Genauigkeit (m), null = unbekannt */
        val verticalAccuracy: Double? = null,
    )

    data class Baro(
        val t: Double,
        /** relative Barometer-Höhe, m */
        val height: Double,
        /** Barometer passt hier zum GPS; sonst kein Update. */
        val usable: Boolean = true,
    )

    /** Geländehöhe unter dem Fix plus Abstand zum Boden, nur auf der Abfahrt selbst. */
    data class Ground(val t: Double, val up: Double, val sigma: Double)

    data class Imu(
        val t: Double,
        /** spezifische Kraft im Gerätesystem, m/s² (im Stand ≈ +9,81 nach oben) */
        val f: Vector3,
        /** Drehrate, rad/s */
        val w: Vector3,
        /** Lage Gerät → Referenz (Nordrichtung beliebig) */
        val q: Quaternion,
    )

    /** Anteil der Barometer-Messungen, die zum GPS passen. */
    val baroUsableShare: Double? get() = if (baro.isEmpty()) null else baro.count { it.usable }.toDouble() / baro.size

    val duration: Double get() = (imu.lastOrNull()?.t ?: 0.0) - (imu.firstOrNull()?.t ?: 0.0)

    companion object {
        const val STANDARD_GRAVITY = 9.80665

        /**
         * Baut die Eingabe aus Sensordaten im Zeitraum [from]…[to] (plus `tuning.margin`).
         * null, wenn zu wenig GPS oder IMU vorhanden ist.
         */
        fun make(
            locations: List<LocationReading>, altitudes: List<AltitudeReading>, batches: List<ImuBatch>,
            from: Time, to: Time, tuning: FusionTuning = FusionTuning.standard,
            terrain: ElevationModel? = null, vertical: VerticalTuning = VerticalTuning.standard,
        ): FusionInput? {
            val start = from - tuning.margin
            val end = to + tuning.margin
            val fixes = locations.filter { it.timestamp in start..end && it.horizontalAccuracy > 0 }.sortedBy { it.timestamp }
            val relevant = batches.filter { it.timestamp >= start - 2 && it.timestamp <= end + 2 }
            if (fixes.size < 5 || relevant.isEmpty()) return null

            // Zeitbasis: Versatz Datum − Laufzeit über alle Pakete robust (Median) schätzen
            val offsets = relevant.map { it.timestamp - it.anchorUptime }.sorted()
            val offset = offsets[offsets.size / 2]
            val t0 = start
            val raw = ArrayList<ImuSample>(relevant.sumOf { it.samples.size })
            for (b in relevant) raw.addAll(b.samples)
            raw.sortBy { it.uptime }
            val convention = QuaternionConvention.detect(raw)
            val imu = ArrayList<Imu>(raw.size)
            var lastT = Double.NEGATIVE_INFINITY
            for (s in raw) {
                val t = s.uptime + offset - t0
                if (t < 0 || t > end - t0 || t <= lastT + 1e-4) continue
                lastT = t
                imu += Imu(t, s.f * -STANDARD_GRAVITY, s.w, convention.deviceToReference(s.q))
            }
            if (imu.size < 50) return null

            val alts = fixes.mapNotNull { it.altitude }.sorted()
            val first = fixes[0]
            val frame = LocalFrame(first.coordinate.latitude, first.coordinate.longitude, if (alts.isEmpty()) 0.0 else alts[alts.size / 2])
            val gnss = fixes.map { r ->
                val enu = frame.enu(r.coordinate.latitude, r.coordinate.longitude, r.altitude ?: frame.altitude)
                val h = max(r.horizontalAccuracy, 1.0)
                val vAcc = r.verticalAccuracy?.takeIf { it > 0 }
                // senkrecht σ = max(vAcc, 3 m) · √2 wie im VerticalEstimator
                val sigmaUp = if (r.altitude == null) 1e3 else max(vAcc ?: (2.5 * h), vertical.minGPSSigma) * vertical.gpsSigmaFactor
                val speed = r.speed?.takeIf { it >= 0 }
                var g = Gnss(
                    t = r.timestamp - t0, position = Vector3(enu.e, enu.n, enu.u), sigma = Vector3(h, h, sigmaUp),
                    speed = speed, verticalAccuracy = if (r.altitude == null) null else vAcc,
                )
                if (speed != null) {
                    val sacc = max(r.speedAccuracy?.takeIf { it > 0 } ?: tuning.defaultSpeedAccuracy, 0.1)
                    val course = r.course
                    if (speed >= tuning.slowSpeed && course != null && course >= 0) {
                        val b = course * PI / 180
                        val cacc = max(r.courseAccuracy?.takeIf { it > 0 } ?: tuning.defaultCourseAccuracyDeg, 1.0)
                        val ux = sin(b); val uy = cos(b)
                        val wx = cos(b); val wy = -sin(b)
                        val along = sacc * sacc
                        val cross = max(speed * cacc * PI / 180, tuning.minCrossTrackSigma).pow(2)
                        g = g.copy(
                            vEast = speed * ux, vNorth = speed * uy,
                            covXX = along * ux * ux + cross * wx * wx,
                            covXY = along * ux * uy + cross * wx * wy,
                            covYY = along * uy * uy + cross * wy * wy,
                            hasVelocity = true,
                        )
                    } else if (speed < tuning.slowSpeed) {
                        val v = (speed + sacc).pow(2)
                        g = g.copy(covXX = v, covXY = 0.0, covYY = v, hasVelocity = true)
                    }
                }
                g
            }
            val baro = markUsableBarometer(
                altitudes.filter { it.timestamp in start..end }.sortedBy { it.timestamp }
                    .map { Baro(it.timestamp - t0, it.relativeAltitude) },
                gnss, vertical,
            )

            // Geländemodell nur auf der Abfahrt selbst (im Rand davor kann man noch im Lift sitzen)
            val ground = ArrayList<Ground>()
            if (terrain != null) {
                val a = from - t0
                val b = to - t0
                for ((r, g) in fixes.zip(gnss)) {
                    if (g.t < a || g.t > b) continue
                    val lat = r.coordinate.latitude
                    val lon = r.coordinate.longitude
                    val dem = terrain.elevation(lat, lon) ?: continue
                    val slope = terrain.slope(lat, lon)?.degrees ?: 0.0
                    val up = frame.enu(lat, lon, dem + tuning.groundClearance).u
                    ground += Ground(g.t, up, tuning.groundSigma + tuning.groundSigmaSlope * tan(min(slope, 60.0) * PI / 180))
                }
            }
            return FusionInput(frame, start, gnss, baro, imu, convention, ground)
        }

        /**
         * Prüft das Barometer nicht-kausal gegen die GPS-Höhe (zentrierter Median über 15 Fixes, Fenster ±90 s,
         * wie der `VerticalEstimator`) und markiert unplausible Messungen.
         */
        fun markUsableBarometer(baro: List<Baro>, gnss: List<Gnss>, tuning: VerticalTuning): List<Baro> {
            val fixes = gnss.filter { tuning.isReliable(it.verticalAccuracy) }
            if (fixes.size < tuning.referenceFixes || baro.size <= 1) return baro
            val (values, counts) = VerticalReanalysis.medianReference(fixes.map { it.position.z }, fixes.map { it.t }, tuning)
            fun baroAt(t: Double): Double? {
                val j = baro.indexOfFirst { it.t >= t }
                if (j < 0) return if (t - baro.last().t < 2) baro.last().height else null
                if (j == 0) return if (baro[0].t - t < 2) baro[0].height else null
                val a = baro[j - 1]
                val b = baro[j]
                return a.height + (b.height - a.height) * (t - a.t) / max(b.t - a.t, 1e-6)
            }
            data class P(val t: Double, val ref: Double, val baro: Double)
            val pairs = fixes.indices.mapNotNull { k ->
                if (!tuning.isMoving(fixes[k].speed) || counts[k] < tuning.minReferenceFixes) return@mapNotNull null
                val b = baroAt(fixes[k].t) ?: return@mapNotNull null
                P(fixes[k].t, values[k], b)
            }
            val noise = tuning.referenceNoise(fixes.mapNotNull { it.verticalAccuracy })
            val verdict = ArrayList<kotlin.Pair<Double, Boolean>>()
            val w = tuning.checkWindow / 2
            for (p in pairs) {
                val win = pairs.filter { abs(it.t - p.t) <= w }
                val c = BaroCheck.evaluate(win.map { it.t }, win.map { it.ref }, win.map { it.baro }, tuning, noise) ?: continue
                verdict += p.t to c.isImplausible(tuning)
            }
            if (verdict.isEmpty()) return baro
            var k = 0
            return baro.map { b ->
                while (k + 1 < verdict.size && abs(verdict[k + 1].first - b.t) <= abs(verdict[k].first - b.t)) k++
                b.copy(usable = !verdict[k].second)
            }
        }
    }
}

/** Ergebnis der Fusion einer Abfahrt: geglättete Bahn mit 25 Hz und Qualität (wie `FusedRun` auf iOS). */
data class FusedRun(
    val startDate: Time,
    val frame: LocalFrame,
    val samples: List<Sample>,
    val quality: Quality,
    val algorithmVersion: Int = ALGORITHM_VERSION,
) {
    data class Sample(
        /** Sekunden ab [FusedRun.startDate] */
        val t: Double,
        /** ENU relativ zu `frame`, m */
        val east: Double, val north: Double, val up: Double,
        val vEast: Double, val vNorth: Double, val vUp: Double,
        /** Lage Gerät → ENU */
        val attitude: Quaternion,
        /** 1σ je Achse, m */
        val sigmaEast: Double, val sigmaNorth: Double, val sigmaUp: Double,
        /** Körpertempo: horizontaler Geschwindigkeitsvektor über 2 s gemittelt, dann Betrag (m/s) */
        val bodySpeed: Double,
        /** Spezifische Kraft aus der IMU quer zur Fahrtrichtung (positiv = links) und nach oben, m/s². */
        val imuForceLateral: Double? = null,
        val imuForceUp: Double? = null,
    ) {
        val horizontalSpeed: Double get() = sqrt(vEast * vEast + vNorth * vNorth)
    }

    /** JSON-Kopf im Binärformat, Schlüssel wie iOS. */
    @Serializable
    data class Quality(
        val gpsAccepted: Int = 0,
        val gpsRejected: Int = 0,
        val velocityAccepted: Int = 0,
        val velocityRejected: Int = 0,
        val zuptUpdates: Int = 0,
        /** Abstand der Scores bester/zweitbester Yaw-Hypothese (klein = unsicher) */
        val yawScoreGap: Double = 0.0,
        val initialYawDeg: Double = 0.0,
        val medianHorizontalSigma: Double = 0.0,
        val attitudeUncertain: Boolean = false,
        /** Zeitpunkte (s ab Start), an denen das Handy umgesteckt wurde */
        val repositions: List<Double> = emptyList(),
        val attitudeSource: FusionTuning.AttitudeSource = FusionTuning.AttitudeSource.APPLE,
        val imuRate: Double = 0.0,
        val computeSeconds: Double = 0.0,
        /** Drehrate der Bahn / Drehrate des Handys um die Senkrechte */
        val bodyTurnRatio: Double? = null,
        val detectedRepositions: List<Double>? = null,
        val baroUsable: Double? = null,
        val gateEscapes: Int? = null,
        val groundUpdates: Int? = null,
    )

    val endDate: Time get() = startDate + (samples.lastOrNull()?.t ?: 0.0)

    fun date(s: Sample): Time = startDate + s.t

    fun coordinate(s: Sample): LocalFrame.Geodetic = frame.geodetic(s.east, s.north, s.up)

    /** Nur der Teil im Zeitraum (ohne den Rand für die Initialisierung). */
    fun trimmed(from: Time, to: Time): FusedRun {
        val a = from - startDate
        val b = to - startDate
        return copy(samples = samples.filter { it.t in a..b })
    }

    companion object {
        /**
         * Version des Verfahrens; neue Version = Ergebnisse neu berechnen.
         * 4: Barometer nur, wenn es zum GPS passt; Höhe über Teilstücke weitergeführt; Geländemodell.
         * 5: Ausgabepunkte in gleichmäßigem Raster (vorher 0–50 ms auseinander).
         */
        const val ALGORITHM_VERSION = 5
    }
}
