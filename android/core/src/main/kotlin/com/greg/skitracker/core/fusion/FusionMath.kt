package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.sensors.Quaternion
import com.greg.skitracker.core.sensors.Vector3
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** 3×3-Matrix, zeilenweise (`m[r * 3 + c]`). Auf iOS `simd_double3x3` (dort spaltenweise indiziert). */
class Mat3(val m: DoubleArray = DoubleArray(9)) {
    operator fun get(r: Int, c: Int) = m[r * 3 + c]
    operator fun set(r: Int, c: Int, v: Double) { m[r * 3 + c] = v }

    operator fun times(b: Mat3): Mat3 {
        val o = DoubleArray(9)
        for (r in 0 until 3) for (c in 0 until 3) {
            o[r * 3 + c] = m[r * 3] * b.m[c] + m[r * 3 + 1] * b.m[3 + c] + m[r * 3 + 2] * b.m[6 + c]
        }
        return Mat3(o)
    }

    operator fun times(v: Vector3) = Vector3(
        m[0] * v.x + m[1] * v.y + m[2] * v.z,
        m[3] * v.x + m[4] * v.y + m[5] * v.z,
        m[6] * v.x + m[7] * v.y + m[8] * v.z,
    )

    operator fun times(f: Double) = Mat3(DoubleArray(9) { m[it] * f })
    operator fun plus(b: Mat3) = Mat3(DoubleArray(9) { m[it] + b.m[it] })
    operator fun unaryMinus() = Mat3(DoubleArray(9) { -m[it] })

    val transpose: Mat3 get() = Mat3(doubleArrayOf(m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]))

    companion object {
        fun diagonal(a: Double, b: Double, c: Double) = Mat3(doubleArrayOf(a, 0.0, 0.0, 0.0, b, 0.0, 0.0, 0.0, c))
        fun rows(r0: Vector3, r1: Vector3, r2: Vector3) =
            Mat3(doubleArrayOf(r0.x, r0.y, r0.z, r1.x, r1.y, r1.z, r2.x, r2.y, r2.z))
    }
}

/** Rotationen (SO(3)), wie `SO3` in `FusionMath.swift`. */
object SO3 {
    val identity: Mat3 get() = Mat3.diagonal(1.0, 1.0, 1.0)

    /** Kreuzprodukt-Matrix [v]×. */
    fun skew(v: Vector3) = Mat3(doubleArrayOf(0.0, -v.z, v.y, v.z, 0.0, -v.x, -v.y, v.x, 0.0))

    fun exp(phi: Vector3): Mat3 {
        val th2 = phi.dot(phi)
        val k = skew(phi)
        val a: Double
        val b: Double
        if (th2 < 1e-16) {
            a = 1.0; b = 0.5
        } else {
            val th = sqrt(th2)
            a = sin(th) / th
            b = (1 - cos(th)) / th2
        }
        return identity + k * a + (k * k) * b
    }

    fun log(r: Mat3): Vector3 {
        val c = min(1.0, max(-1.0, (r[0, 0] + r[1, 1] + r[2, 2] - 1) / 2))
        val th = acos(c)
        val w = Vector3(r[2, 1] - r[1, 2], r[0, 2] - r[2, 0], r[1, 0] - r[0, 1])
        if (th < 1e-7) return w * 0.5
        return w * (th / (2 * sin(th)))
    }

    /** Rotationsmatrix einer Einheitsquaternion. */
    fun matrix(q: Quaternion): Mat3 {
        val n = q.normalized
        val x = n.x; val y = n.y; val z = n.z; val w = n.w
        return Mat3(
            doubleArrayOf(
                1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w),
                2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w),
                2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y),
            ),
        )
    }

    fun quaternion(r: Mat3): Quaternion {
        val tr = r[0, 0] + r[1, 1] + r[2, 2]
        val q = if (tr > 0) {
            val s = sqrt(tr + 1) * 2
            Quaternion((r[2, 1] - r[1, 2]) / s, (r[0, 2] - r[2, 0]) / s, (r[1, 0] - r[0, 1]) / s, 0.25 * s)
        } else if (r[0, 0] > r[1, 1] && r[0, 0] > r[2, 2]) {
            val s = sqrt(1 + r[0, 0] - r[1, 1] - r[2, 2]) * 2
            Quaternion(0.25 * s, (r[0, 1] + r[1, 0]) / s, (r[0, 2] + r[2, 0]) / s, (r[2, 1] - r[1, 2]) / s)
        } else if (r[1, 1] > r[2, 2]) {
            val s = sqrt(1 + r[1, 1] - r[0, 0] - r[2, 2]) * 2
            Quaternion((r[0, 1] + r[1, 0]) / s, 0.25 * s, (r[1, 2] + r[2, 1]) / s, (r[0, 2] - r[2, 0]) / s)
        } else {
            val s = sqrt(1 + r[2, 2] - r[0, 0] - r[1, 1]) * 2
            Quaternion((r[0, 2] + r[2, 0]) / s, (r[1, 2] + r[2, 1]) / s, 0.25 * s, (r[1, 0] - r[0, 1]) / s)
        }
        return q.normalized
    }

    fun rotZ(a: Double) = Mat3(doubleArrayOf(cos(a), -sin(a), 0.0, sin(a), cos(a), 0.0, 0.0, 0.0, 1.0))

    data class Euler(val roll: Double, val pitch: Double, val yaw: Double)

    /** roll, pitch, yaw (rad) für R = Rz(yaw) Ry(pitch) Rx(roll). */
    fun euler(r: Mat3): Euler {
        val yaw = atan2(r[1, 0], r[0, 0])
        val pitch = -asin(min(1.0, max(-1.0, r[2, 0])))
        val roll = atan2(r[2, 1], r[2, 2])
        return Euler(roll, pitch, yaw)
    }

    /** Orthonormalisieren (gegen Rundungsfehler nach vielen Schritten). */
    fun orthonormalize(r: Mat3): Mat3 = matrix(quaternion(r))
}

/** Dichte Matrix (zeilenweise), für die 16 Fehlerzustände und kleine Messmodelle. */
class Matrix(val rows: Int, val cols: Int, val data: DoubleArray = DoubleArray(rows * cols)) {
    operator fun get(r: Int, c: Int) = data[r * cols + c]
    operator fun set(r: Int, c: Int, v: Double) { data[r * cols + c] = v }

    fun copy() = Matrix(rows, cols, data.copyOf())

    val transposed: Matrix
        get() {
            val t = Matrix(cols, rows)
            for (r in 0 until rows) for (c in 0 until cols) t.data[c * rows + r] = data[r * cols + c]
            return t
        }

    operator fun times(b: Matrix): Matrix {
        require(cols == b.rows)
        val c = Matrix(rows, b.cols)
        val n = b.cols
        for (i in 0 until rows) {
            val ci = i * n
            for (k in 0 until cols) {
                val a = data[i * cols + k]
                if (a == 0.0) continue
                val bk = k * n
                for (j in 0 until n) c.data[ci + j] += a * b.data[bk + j]
            }
        }
        return c
    }

    operator fun plus(b: Matrix) = Matrix(rows, cols, DoubleArray(data.size) { data[it] + b.data[it] })
    operator fun minus(b: Matrix) = Matrix(rows, cols, DoubleArray(data.size) { data[it] - b.data[it] })

    fun times(v: DoubleArray): DoubleArray {
        require(v.size == cols)
        return DoubleArray(rows) { r ->
            var s = 0.0
            for (c in 0 until cols) s += data[r * cols + c] * v[c]
            s
        }
    }

    val diagonalValues: DoubleArray get() = DoubleArray(min(rows, cols)) { this[it, it] }

    /** Symmetrisch machen: (A + Aᵀ)/2. */
    val symmetrized: Matrix
        get() {
            val o = Matrix(rows, cols)
            for (r in 0 until rows) for (c in 0 until cols) o.data[r * cols + c] = 0.5 * (this[r, c] + this[c, r])
            return o
        }

    fun scaled(f: Double) = Matrix(rows, cols, DoubleArray(data.size) { data[it] * f })

    /** Inverse kleiner Matrizen (Messmodelle bis 3×3) per Gauß-Jordan mit Pivotsuche. */
    val inverse: Matrix?
        get() {
            require(rows == cols)
            val n = rows
            val a = data.copyOf()
            val inv = identity(n).data
            for (col in 0 until n) {
                var pivot = col
                for (r in col until n) if (abs(a[r * n + col]) > abs(a[pivot * n + col])) pivot = r
                if (abs(a[pivot * n + col]) <= 1e-300) return null
                if (pivot != col) for (k in 0 until n) {
                    var t = a[col * n + k]; a[col * n + k] = a[pivot * n + k]; a[pivot * n + k] = t
                    t = inv[col * n + k]; inv[col * n + k] = inv[pivot * n + k]; inv[pivot * n + k] = t
                }
                val d = a[col * n + col]
                for (k in 0 until n) { a[col * n + k] /= d; inv[col * n + k] /= d }
                for (r in 0 until n) {
                    if (r == col) continue
                    val f = a[r * n + col]
                    if (f == 0.0) continue
                    for (k in 0 until n) { a[r * n + k] -= f * a[col * n + k]; inv[r * n + k] -= f * inv[col * n + k] }
                }
            }
            return Matrix(n, n, inv)
        }

    /** Determinante kleiner Matrizen (bis 3×3). */
    val determinant: Double
        get() = when (rows) {
            1 -> data[0]
            2 -> data[0] * data[3] - data[1] * data[2]
            3 -> data[0] * (data[4] * data[8] - data[5] * data[7]) -
                data[1] * (data[3] * data[8] - data[5] * data[6]) +
                data[2] * (data[3] * data[7] - data[4] * data[6])
            else -> choleskyLogDet(this)?.let { exp(it) } ?: 0.0
        }

    companion object {
        fun identity(n: Int): Matrix {
            val m = Matrix(n, n)
            for (i in 0 until n) m.data[i * n + i] = 1.0
            return m
        }

        fun diagonal(vararg d: Double): Matrix {
            val m = Matrix(d.size, d.size)
            for (i in d.indices) m.data[i * d.size + i] = d[i]
            return m
        }

        /** Löst A·X = B für symmetrisch positiv definites A (Cholesky). null, wenn A nicht SPD ist. */
        fun solveSPD(a: Matrix, b: Matrix): Matrix? {
            val n = a.rows
            val l = cholesky(a) ?: return null
            val x = b.copy()
            for (c in 0 until b.cols) {
                for (i in 0 until n) {
                    var s = x[i, c]
                    for (k in 0 until i) s -= l[i * n + k] * x[k, c]
                    x[i, c] = s / l[i * n + i]
                }
                for (i in n - 1 downTo 0) {
                    var s = x[i, c]
                    for (k in i + 1 until n) s -= l[k * n + i] * x[k, c]
                    x[i, c] = s / l[i * n + i]
                }
            }
            return x
        }

        private fun cholesky(a: Matrix): DoubleArray? {
            val n = a.rows
            val l = DoubleArray(n * n)
            for (i in 0 until n) for (j in 0..i) {
                var s = a[i, j]
                for (k in 0 until j) s -= l[i * n + k] * l[j * n + k]
                if (i == j) {
                    if (s <= 0) return null
                    l[i * n + i] = sqrt(s)
                } else {
                    l[i * n + j] = s / l[j * n + j]
                }
            }
            return l
        }

        fun choleskyLogDet(a: Matrix): Double? {
            val l = cholesky(a) ?: return null
            var s = 0.0
            for (i in 0 until a.rows) s += 2 * ln(l[i * a.rows + i])
            return s
        }
    }
}
