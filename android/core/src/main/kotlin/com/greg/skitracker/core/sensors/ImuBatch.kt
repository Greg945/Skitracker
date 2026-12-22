package com.greg.skitracker.core.sensors

import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.Serializable
import kotlin.math.atan2
import kotlin.math.sqrt

/** Einheitsquaternion (Hamilton, x y z w) für die Lage des Handys, wie `CMQuaternion`. Gegenstück zu `ImuBatch.swift`. */
@Serializable
data class Quaternion(val x: Double, val y: Double, val z: Double, val w: Double) {
    val conjugate: Quaternion get() = Quaternion(-x, -y, -z, w)

    val normalized: Quaternion
        get() {
            val n = sqrt(x * x + y * y + z * z + w * w)
            return if (n > 0) Quaternion(x / n, y / n, z / n, w / n) else IDENTITY
        }

    operator fun times(b: Quaternion) = Quaternion(
        w * b.x + x * b.w + y * b.z - z * b.y,
        w * b.y - x * b.z + y * b.w + z * b.x,
        w * b.z + x * b.y - y * b.x + z * b.w,
        w * b.w - x * b.x - y * b.y - z * b.z,
    )

    /** Dreht einen Vektor: q · v · q*. */
    fun rotate(v: Vector3): Vector3 {
        val u = Vector3(x, y, z)
        val t = u.cross(v) * 2.0
        return v + t * w + u.cross(t)
    }

    /** Rotationsvektor (Achse × Winkel, rad). */
    val rotationVector: Vector3
        get() {
            val q = if (w < 0) Quaternion(-x, -y, -z, -w) else this
            val s = sqrt(q.x * q.x + q.y * q.y + q.z * q.z)
            if (s <= 1e-12) return Vector3(2 * q.x, 2 * q.y, 2 * q.z)
            val angle = 2 * atan2(s, q.w)
            return Vector3(q.x / s * angle, q.y / s * angle, q.z / s * angle)
        }

    companion object {
        val IDENTITY = Quaternion(0.0, 0.0, 0.0, 1.0)
    }
}

/** Eine einzelne Messung der Bewegungssensoren, Einheiten wie CoreMotion (Android rechnet vorher um). */
data class ImuSample(
    /** Sensor-Zeitstempel, Sekunden seit Gerätestart (roh). */
    val uptime: Double,
    /** Gesamte Beschleunigung (Schwerkraft + Nutzerbeschleunigung) im Gerätesystem, g; flach mit Display oben ≈ (0, 0, −1). */
    val f: Vector3,
    /** Drehrate, rad/s. */
    val w: Vector3,
    /** Lage, Referenz z senkrecht, Nord beliebig. */
    val q: Quaternion,
)

/** Ein Paket IMU-Messungen (etwa eine Sekunde) mit Zeitanker: Datum und Gerätelaufzeit im selben Moment. */
data class ImuBatch(
    val timestamp: Time,
    val anchorUptime: Double,
    val samples: List<ImuSample>,
) {
    /** Datum einer Messung über den Anker des Pakets. */
    fun date(sample: ImuSample): Time = timestamp + (sample.uptime - anchorUptime)
}

/** Bündelt einzelne Messungen zu Paketen (höchstens eins pro `interval`). */
class ImuBatcher(val interval: Double = 1.0) {
    private var samples = ArrayList<ImuSample>(128)
    private var firstUptime: Double? = null

    fun add(s: ImuSample, now: Time, uptime: Double): ImuBatch? {
        if (firstUptime == null) firstUptime = s.uptime
        samples.add(s)
        val first = firstUptime ?: return null
        if (s.uptime - first < interval - 1e-6) return null
        return take(now, uptime)
    }

    fun flush(now: Time, uptime: Double): ImuBatch? = if (samples.isEmpty()) null else take(now, uptime)

    private fun take(now: Time, uptime: Double): ImuBatch {
        val out = ImuBatch(now, uptime, samples)
        samples = ArrayList(128)
        firstUptime = null
        return out
    }
}

/** Welche Richtung die Lage-Quaternion beschreibt; wird aus den Daten bestimmt. */
enum class QuaternionConvention {
    /** q dreht Gerät → Referenz. */
    DEVICE_TO_REFERENCE,
    /** q dreht Referenz → Gerät. */
    REFERENCE_TO_DEVICE;

    fun deviceToReference(q: Quaternion): Quaternion = if (this == DEVICE_TO_REFERENCE) q else q.conjugate

    /** Schwerkraftrichtung im Gerätesystem (Länge 1, zeigt nach unten), wie `CMDeviceMotion.gravity`. */
    fun gravity(q: Quaternion): Vector3 = deviceToReference(q).conjugate.rotate(Vector3(0.0, 0.0, -1.0))

    companion object {
        fun detect(samples: List<ImuSample>): QuaternionConvention {
            var errA = 0.0
            var errB = 0.0
            var rotating = 0
            for (i in 0 until samples.size - 1) {
                val a = samples[i]
                val b = samples[i + 1]
                val dt = b.uptime - a.uptime
                val w = (a.w + b.w) * 0.5
                if (dt <= 0 || dt >= 0.1 || w.length <= 0.3) continue
                rotating++
                val dA = (a.q.conjugate * b.q).rotationVector * (1 / dt)
                val dB = (a.q * b.q.conjugate).rotationVector * (1 / dt)
                errA += (dA - w).length
                errB += (dB - w).length
            }
            if (rotating >= 20) return if (errA <= errB) DEVICE_TO_REFERENCE else REFERENCE_TO_DEVICE
            var mean = Vector3.ZERO
            var gA = Vector3.ZERO
            var gB = Vector3.ZERO
            for (s in samples) {
                mean += s.f
                gA += DEVICE_TO_REFERENCE.gravity(s.q)
                gB += REFERENCE_TO_DEVICE.gravity(s.q)
            }
            return if ((mean - gA).length <= (mean - gB).length) DEVICE_TO_REFERENCE else REFERENCE_TO_DEVICE
        }
    }
}
