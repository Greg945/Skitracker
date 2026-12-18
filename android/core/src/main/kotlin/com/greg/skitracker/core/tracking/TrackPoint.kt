package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.APPLE_REFERENCE_OFFSET
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.sensors.MotionReading
import kotlinx.serialization.Serializable
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.max

/** Ein gespeicherter, gefilterter Punkt der Aufzeichnung. */
@Serializable
data class TrackPoint(
    val timestamp: Time,
    val coordinate: GeoPoint,
    /** Fusionierte Höhe (Barometer + GPS), m über Meer. */
    val altitude: Double,
    /** Geglättete Geschwindigkeit, m/s. */
    val speed: Double,
    val horizontalAccuracy: Double,
    /** Bewegungssensoren seit dem vorigen Punkt (nur mit Technik-Analyse). */
    val motion: PointMotion? = null,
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
) {
    /** Fasst eine weitere Sekunde dazu. */
    fun adding(m: MotionReading): PointMotion = PointMotion(
        yawRate = m.yawRate?.takeIf { abs(it) > abs(yawRate) } ?: yawRate,
        turnSwitches = turnSwitches + (m.turnSwitches ?: 0),
        maxG = m.maxG?.let { max(maxG, it) } ?: maxG,
        airtime = m.airtime?.let { max(airtime, it) } ?: airtime,
    )
}

/**
 * Kompakte Binärkodierung für viele Punkte (Little Endian), bitgleich mit iOS (`TrackPointCodec`).
 * Version 1: 36 Byte pro Punkt; Version 2: zusätzlich 16 Byte Bewegungswerte (NaN = keine).
 * Zeit als Sekunden seit 1.1.2001 (Apple-Referenzdatum). Siehe docs/formats.md.
 */
object TrackPointCodec {
    const val VERSION: Byte = 1
    const val MOTION_VERSION: Byte = 2
    const val BYTES_PER_POINT = 36
    const val BYTES_PER_MOTION_POINT = 52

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
            if (!withMotion) continue
            val m = p.motion
            buf.putFloat(m?.yawRate?.toFloat() ?: Float.NaN)
            buf.putFloat(m?.turnSwitches?.toFloat() ?: Float.NaN)
            buf.putFloat(m?.maxG?.toFloat() ?: Float.NaN)
            buf.putFloat(m?.airtime?.toFloat() ?: Float.NaN)
        }
        return buf.array()
    }

    fun decode(data: ByteArray): List<TrackPoint> {
        if (data.isEmpty()) return emptyList()
        val first = data[0]
        if (first != VERSION && first != MOTION_VERSION) return emptyList()
        val withMotion = first == MOTION_VERSION
        val stride = if (withMotion) BYTES_PER_MOTION_POINT else BYTES_PER_POINT
        val count = (data.size - 1) / stride
        val buf = ByteBuffer.wrap(data, 1, data.size - 1).order(ByteOrder.LITTLE_ENDIAN)
        val points = ArrayList<TrackPoint>(count)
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
            }
            points.add(
                TrackPoint(
                    timestamp = t + APPLE_REFERENCE_OFFSET,
                    coordinate = GeoPoint(lat, lon),
                    altitude = alt.toDouble(), speed = speed.toDouble(), horizontalAccuracy = acc.toDouble(),
                    motion = motion,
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
