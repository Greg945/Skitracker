package com.greg.skitracker.core.fusion

import com.greg.skitracker.core.sensors.Vector3
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Unterschied zweier Fusionen derselben Abfahrt, z. B. Variante A (Lagesensor) gegen B (Gyroskop)
 * (wie `FusionComparison.swift`). Verglichen werden Messungen zur selben Zeit (± 20 ms).
 */
data class FusionComparison(
    val count: Int,
    val horizontalMedian: Double,
    val horizontalRMS: Double,
    val horizontalMax: Double,
    val verticalMax: Double,
    val speedRMS: Double,
    val tiltMedian: Double,
    val tiltMax: Double,
    val yawMedian: Double,
    val yawMax: Double,
) {
    companion object {
        fun of(a: FusedRun, b: FusedRun): FusionComparison? {
            val h = ArrayList<Double>()
            val v = ArrayList<Double>()
            val speed = ArrayList<Double>()
            val tilt = ArrayList<Double>()
            val yaw = ArrayList<Double>()
            val shift = b.startDate - a.startDate
            val sameFrame = a.frame == b.frame
            var j = 0
            val down = Vector3(0.0, 0.0, -1.0)
            for (s in a.samples) {
                val t = s.t - shift
                while (j + 1 < b.samples.size && abs(b.samples[j + 1].t - t) <= abs(b.samples[j].t - t)) j++
                if (j >= b.samples.size || abs(b.samples[j].t - t) > 0.02) continue
                val o = b.samples[j]
                var e = o.east
                var n = o.north
                var u = o.up
                if (!sameFrame) {
                    val c = b.coordinate(o)
                    val enu = a.frame.enu(c.latitude, c.longitude, c.altitude)
                    e = enu.e; n = enu.n; u = enu.u
                }
                val de = s.east - e
                val dn = s.north - n
                h += sqrt(de * de + dn * dn)
                v += abs(s.up - u)
                speed += abs(s.horizontalSpeed - o.horizontalSpeed)
                val ra = SO3.matrix(s.attitude)
                val rb = SO3.matrix(o.attitude)
                val ga = ra.transpose * down
                val gb = rb.transpose * down
                tilt += acos(min(max(ga.dot(gb), -1.0), 1.0)) * 180 / PI
                var dy = abs(SO3.euler(ra).yaw - SO3.euler(rb).yaw) * 180 / PI
                dy %= 360
                yaw += if (dy > 180) 360 - dy else dy
            }
            if (h.isEmpty()) return null
            fun median(x: List<Double>) = x.sorted()[x.size / 2]
            fun rms(x: List<Double>) = sqrt(x.sumOf { it * it } / x.size)
            return FusionComparison(
                h.size, median(h), rms(h), h.max(), v.max(), rms(speed), median(tilt), tilt.max(), median(yaw), yaw.max(),
            )
        }
    }
}
