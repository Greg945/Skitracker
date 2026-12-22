package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.APPLE_REFERENCE_OFFSET
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.sensors.MotionReading
import com.greg.skitracker.core.sensors.MotionTuning
import kotlinx.serialization.Serializable
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.max
import kotlin.math.min

/** Ein gespeicherter, gefilterter Punkt der Aufzeichnung. */
@Serializable
data class TrackPoint(
    val timestamp: Time,
    val coordinate: GeoPoint,
    /** Höhe aus dem [VerticalEstimator] (Barometer-Verlauf oder geglättete GPS-Höhe), m über Meer. */
    val altitude: Double,
    /** Geglättete Geschwindigkeit, m/s. */
    val speed: Double,
    val horizontalAccuracy: Double,
    /** Bewegungssensoren seit dem vorigen Punkt (nur mit Technik-Analyse). */
    val motion: PointMotion? = null,
    /** Woher [altitude] stammt (null = ältere Daten ohne Angabe). */
    val altitudeSource: AltitudeSource? = null,
    /** Rohe GPS-Höhe dieses Fixes und ihre Genauigkeit (null = keine, z. B. Stand-Punkt). */
    val gpsAltitude: Double? = null,
    val gpsVerticalAccuracy: Double? = null,
)

/** Technik-Werte der Bewegungssensoren zwischen zwei Trackpunkten. */
@Serializable
data class PointMotion(
    /** Stärkste Drehrate um die Senkrechte, rad/s; positiv = Linkskurve. */
    val yawRate: Double = 0.0,
    val turnSwitches: Int = 0,
    /** Höchste Gesamtbeschleunigung, g. */
    val maxG: Double = 1.0,
    /** Längste Flugzeit eines Sprungs, s (0 = keiner). */
    val airtime: Double = 0.0,
    /** Kurvenlage zum Zeitpunkt der stärksten Drehung, Grad, mit Vorzeichen (positiv = links). */
    val lean: Double? = null,
    /** Kurvenradius r = v/|ω| zum selben Zeitpunkt, m. */
    val radius: Double? = null,
    /** Mittlere Drehrate um die Senkrechte über den Zeitraum, rad/s. */
    val meanYawRate: Double? = null,
) {
    /** Fasst eine weitere Sekunde dazu (ohne Kurvenlage; die setzt die Engine mit dem Tempo). */
    fun adding(m: MotionReading): PointMotion = copy(
        yawRate = m.yawRate?.takeIf { abs(it) > abs(yawRate) } ?: yawRate,
        turnSwitches = turnSwitches + (m.turnSwitches ?: 0),
        maxG = m.maxG?.let { max(maxG, it) } ?: maxG,
        airtime = m.airtime?.let { max(airtime, it) } ?: airtime,
    )

    companion object {
        /** Kurvenlage und Radius aus Drehrate und zeitgleichem Tempo, null unter `minLeanSpeed`. */
        fun lean(speed: Double, yawRate: Double, tuning: MotionTuning): Pair<Double, Double?>? {
            if (speed < tuning.minLeanSpeed) return null
            val angle = min(atan(abs(speed * yawRate) / 9.81) * 180 / PI, 75.0)
            val r = if (abs(yawRate) > 1e-6) speed / abs(yawRate) else Double.POSITIVE_INFINITY
            val radius = if (r >= tuning.minRadius && r <= tuning.maxRadius) r else null
            return (angle * (if (yawRate >= 0) 1 else -1)) to radius
        }
    }
}

/**
 * Kompakte Binärkodierung für viele Punkte (Little Endian), bitgleich mit iOS (`TrackPointCodec`).
 * Versionen 1–5 siehe docs/formats.md; geschrieben werden nur 4 (ohne Bewegung) und 5 (mit Bewegung).
 * Zeit als Sekunden seit 1.1.2001 (Apple-Referenzdatum).
 */
object TrackPointCodec {
    const val VERSION: Byte = 4
    const val MOTION_VERSION: Byte = 5
    const val BYTES_PER_POINT = 45
    const val BYTES_PER_MOTION_POINT = 73

    fun stride(version: Int): Int? = when (version) {
        1 -> 36; 2 -> 52; 3 -> 64; 4 -> BYTES_PER_POINT; 5 -> BYTES_PER_MOTION_POINT; else -> null
    }

    fun encode(points: List<TrackPoint>): ByteArray {
        val withMotion = points.any { it.motion != null }
        val stride = if (withMotion) BYTES_PER_MOTION_POINT else BYTES_PER_POINT
        val buf = ByteBuffer.allocate(1 + points.size * stride).order(ByteOrder.LITTLE_ENDIAN)
        buf.put(if (withMotion) MOTION_VERSION else VERSION)
        for (p in points) {
            buf.putDouble(p.timestamp - APPLE_REFERENCE_OFFSET)
            buf.putDouble(p.coordinate.latitude)
            buf.putDouble(p.coordinate.longitude)
            buf.putFloat(p.altitude.toFloat())
            buf.putFloat(p.speed.toFloat())
            buf.putFloat(p.horizontalAccuracy.toFloat())
            if (withMotion) {
                val m = p.motion
                buf.putFloat(m?.yawRate?.toFloat() ?: Float.NaN)
                buf.putFloat(m?.turnSwitches?.toFloat() ?: Float.NaN)
                buf.putFloat(m?.maxG?.toFloat() ?: Float.NaN)
                buf.putFloat(m?.airtime?.toFloat() ?: Float.NaN)
                buf.putFloat(m?.lean?.toFloat() ?: Float.NaN)
                buf.putFloat(m?.radius?.toFloat() ?: Float.NaN)
                buf.putFloat(m?.meanYawRate?.toFloat() ?: Float.NaN)
            }
            buf.putFloat(p.gpsAltitude?.toFloat() ?: Float.NaN)
            buf.putFloat(p.gpsVerticalAccuracy?.toFloat() ?: Float.NaN)
            buf.put((p.altitudeSource?.raw ?: 0).toByte())
        }
        return buf.array()
    }

    fun decode(data: ByteArray): List<TrackPoint> {
        if (data.isEmpty()) return emptyList()
        val first = data[0].toInt()
        val stride = stride(first) ?: return emptyList()
        val withMotion = first == 2 || first == 3 || first == 5
        val v3 = first == 3 || first == 5
        val withAltitude = first == 4 || first == 5
        val count = (data.size - 1) / stride
        val buf = ByteBuffer.wrap(data, 1, data.size - 1).order(ByteOrder.LITTLE_ENDIAN)
        val points = ArrayList<TrackPoint>(count)
        fun Float.orNull(): Double? = if (isNaN()) null else toDouble()
        repeat(count) {
            val t = buf.getDouble()
            val lat = buf.getDouble()
            val lon = buf.getDouble()
            val alt = buf.getFloat()
            val speed = buf.getFloat()
            val acc = buf.getFloat()
            var motion: PointMotion? = null
            if (withMotion) {
                val yaw = buf.getFloat()
                val turns = buf.getFloat()
                val g = buf.getFloat()
                val air = buf.getFloat()
                if (!yaw.isNaN()) motion = PointMotion(yaw.toDouble(), turns.toInt(), g.toDouble(), air.toDouble())
                if (v3) {
                    val lean = buf.getFloat()
                    val radius = buf.getFloat()
                    val mean = buf.getFloat()
                    motion = motion?.copy(lean = lean.orNull(), radius = radius.orNull(), meanYawRate = mean.orNull())
                }
            }
            var gps: Double? = null
            var vAcc: Double? = null
            var source: AltitudeSource? = null
            if (withAltitude) {
                gps = buf.getFloat().orNull()
                vAcc = buf.getFloat().orNull()
                source = AltitudeSource.fromRaw(buf.get().toInt() and 0xFF)
            }
            points.add(
                TrackPoint(
                    timestamp = t + APPLE_REFERENCE_OFFSET,
                    coordinate = GeoPoint(lat, lon),
                    altitude = alt.toDouble(), speed = speed.toDouble(), horizontalAccuracy = acc.toDouble(),
                    motion = motion, altitudeSource = source, gpsAltitude = gps, gpsVerticalAccuracy = vAcc,
                ),
            )
        }
        return points
    }
}

/** Punkte und ausgewertete Abschnitte eines Tages, direkt übergeben statt aus dem Speicher geladen. */
data class TrackData(
    val points: List<TrackPoint>,
    val segments: List<Segment>,
    val resortID: String?,
) {
    /** Wann ausgewertet wurde (Uhrzeit des letzten Punkts). */
    val asOf: Time? get() = points.lastOrNull()?.timestamp
}
