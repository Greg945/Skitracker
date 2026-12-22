package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.sensors.Vector3
import kotlin.math.ln
import kotlin.math.max

/**
 * Error-State-Kalman-Filter (INS/GNSS lose gekoppelt) mit 16 Fehlerzuständen (wie `Eskf.swift`):
 * δp(3), δv(3), δθ(3, lokal im Gerätesystem), δb_a(3), δb_g(3), δb_baro(1).
 * Nominal: p, v (ENU), R (Gerät → ENU), b_a, b_g, b_baro.
 */
class Eskf(g: Double, val tuning: FusionTuning) {
    var p = Vector3.ZERO
    var v = Vector3.ZERO
    var R = SO3.identity
    var ba = Vector3.ZERO
    var bg = Vector3.ZERO
    var bb = 0.0
    var P = Matrix.identity(N)

    val gravity = Vector3(0.0, 0.0, -g)

    /**
     * Ein IMU-Schritt mit vorintegrierten Inkrementen (Gerätesystem am Anfang des Schritts).
     * Gibt die Übergangsmatrix F zurück (für die Glättung).
     */
    fun predict(dtheta: Vector3, dv: Vector3, dp: Vector3, dt: Double): Matrix {
        val dth = dtheta - bg * dt
        val dvb = dv - ba * dt
        val dpb = dp - ba * (0.5 * dt * dt)
        val r0 = R
        p = p + v * dt + r0 * dpb + gravity * (0.5 * dt * dt)
        v = v + r0 * dvb + gravity * dt
        val dR = SO3.exp(dth)
        R = r0 * dR

        val f = Matrix.identity(N)
        set(f, 0, 3, SO3.identity * dt)
        set(f, 0, 6, -(r0 * SO3.skew(dpb)))
        set(f, 0, 9, r0 * (-0.5 * dt * dt))
        set(f, 3, 6, -(r0 * SO3.skew(dvb)))
        set(f, 3, 9, r0 * (-dt))
        set(f, 6, 6, dR.transpose)
        set(f, 6, 12, SO3.identity * (-dt))
        val t = tuning
        val q = DoubleArray(N)
        for (i in 3 until 6) q[i] = t.accNoise * t.accNoise * dt
        for (i in 6 until 9) q[i] = t.gyroNoise * t.gyroNoise * dt
        for (i in 9 until 12) q[i] = t.accBiasWalk * t.accBiasWalk * dt
        for (i in 12 until 15) q[i] = t.gyroBiasWalk * t.gyroBiasWalk * dt
        q[15] = t.baroBiasWalk * t.baroBiasWalk * dt
        val newP = f * P * f.transposed
        for (i in 0 until N) newP[i, i] = newP[i, i] + q[i]
        P = newP
        return f
    }

    /** [dx]: angewandte Korrektur (null = abgelehnt), [nis]: normierte Innovation. */
    class UpdateResult(val dx: DoubleArray?, val nis: Double, val logDetS: Double)

    /** Kalman-Update mit Joseph-Form. [gate]: χ²-Prüfung (99,9 %). */
    fun update(innovation: DoubleArray, h: Matrix, noise: Matrix, gate: Boolean): UpdateResult {
        val pht = P * h.transposed
        val s = h * pht + noise
        val sInv = s.inverse ?: return UpdateResult(null, Double.POSITIVE_INFINITY, 0.0)
        val sy = sInv.times(innovation)
        var nis = 0.0
        for (i in innovation.indices) nis += innovation[i] * sy[i]
        val logDet = ln(max(s.determinant, 1e-300))
        if (gate && nis > (CHI2[innovation.size] ?: Double.POSITIVE_INFINITY)) return UpdateResult(null, nis, logDet)
        val k = pht * sInv
        val dx = k.times(innovation)
        val ikh = Matrix.identity(N) - k * h
        P = (ikh * P * ikh.transposed + k * noise * k.transposed).symmetrized
        inject(dx)
        return UpdateResult(dx, nis, logDet)
    }

    /** Fehler in den Nominalzustand übernehmen (Fehlerzustand danach null). */
    fun inject(dx: DoubleArray) {
        p += Vector3(dx[0], dx[1], dx[2])
        v += Vector3(dx[3], dx[4], dx[5])
        R = R * SO3.exp(Vector3(dx[6], dx[7], dx[8]))
        ba += Vector3(dx[9], dx[10], dx[11])
        bg += Vector3(dx[12], dx[13], dx[14])
        bb += dx[15]
    }

    companion object {
        const val N = 16
        val CHI2 = mapOf(1 to 10.828, 2 to 13.816, 3 to 16.266)

        fun set(m: Matrix, r: Int, c: Int, b: Mat3) {
            for (i in 0 until 3) for (j in 0 until 3) m[r + i, c + j] = b[i, j]
        }

        val hPosition = Matrix(3, N).also { for (i in 0 until 3) it[i, i] = 1.0 }
        val hVelocity2D = Matrix(2, N).also { it[0, 3] = 1.0; it[1, 4] = 1.0 }
        val hVelocity3D = Matrix(3, N).also { for (i in 0 until 3) it[i, 3 + i] = 1.0 }
        val hGyroBias = Matrix(3, N).also { for (i in 0 until 3) it[i, 12 + i] = 1.0 }

        /** Höhe allein (Geländemodell): U */
        val hHeight = Matrix(1, N).also { it[0, 2] = 1.0 }

        /** Barometer: h_rel = U − b_baro */
        val hBaro = Matrix(1, N).also { it[0, 2] = 1.0; it[0, 15] = -1.0 }
    }
}
