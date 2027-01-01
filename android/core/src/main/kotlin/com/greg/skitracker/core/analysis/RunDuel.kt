package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.geo.Planar
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.SegmentTuning
import com.greg.skitracker.core.tracking.TrackPoint
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Zwei Fahrten auf derselben Piste, Meter für Meter: wo Zeit verloren ging oder gewonnen wurde (wie `RunDuel.swift`).
 *
 * Beide Spuren werden auf eine gemeinsame Mittellinie gelegt (die geglättete Spur der ersten Fahrt). Die gefahrene Strecke taugt
 * dafür nicht: Wer weite Schwünge fährt, legt auf demselben Hang mehr Meter zurück.
 */
class RunDuel private constructor(
    val samples: List<Sample>,
    /** Wo diese Fahrt am meisten verloren und gewonnen hat (null = nirgends nennenswert). */
    val worst: Stretch?,
    val best: Stretch?,
    /** Stehzeit auf dem gemeinsamen Stück, s. */
    val stopped: Double,
    val otherStopped: Double,
) {
    /** [gap]: Vorsprung (negativ) bzw. Rückstand (positiv) dieser Fahrt, s. Tempo beider Fahrten in m/s. */
    data class Sample(val distance: Double, val gap: Double, val speed: Double, val otherSpeed: Double)

    /** Teilstück mit der größten Veränderung des Abstands; [change] verloren (positiv) bzw. gewonnen (negativ), s. */
    data class Stretch(val from: Double, val to: Double, val change: Double)

    val gap: Double get() = samples.lastOrNull()?.gap ?: 0.0
    val length: Double get() = samples.lastOrNull()?.distance ?: 0.0

    /** Wann eine Stelle zum ersten Mal erreicht war, `along` steigt streng. */
    data class Progress(val along: Double, val time: Double, val speed: Double)

    companion object {
        const val STEP = 25.0
        const val STRETCH_LENGTH = 200.0
        /** So weit darf eine Fahrt neben der Mittellinie liegen, m. */
        const val MAX_OFFSET = 70.0
        const val MIN_LENGTH = 300.0
        /** Kleinere Unterschiede auf einem Teilstück liegen im Messfehler, s. */
        const val MIN_CHANGE = 1.5

        /** null, wenn sich beide nicht auf mindestens 300 m vergleichen lassen. */
        fun of(run: List<TrackPoint>, other: List<TrackPoint>): RunDuel? {
            if (run.size <= 10 || other.size <= 10) return null
            val line = CenterLine.of(run) ?: return null
            val a = line.progress(run)
            val b = line.progress(other)
            if (a.isEmpty() || b.isEmpty()) return null
            val from = max(a.first().along, b.first().along)
            val to = min(a.last().along, b.last().along)
            if (to - from < MIN_LENGTH) return null
            val ia = intArrayOf(0); val ib = intArrayOf(0)
            val startA = value(a, from, ia) ?: return null
            val startB = value(b, from, ib) ?: return null
            val out = mutableListOf<Sample>()
            var d = 0.0
            while (d <= to - from + 1e-9) {
                val x = value(a, from + d, ia) ?: break
                val y = value(b, from + d, ib) ?: break
                out += Sample(d, (x.time - startA.time) - (y.time - startB.time), x.speed, y.speed)
                d += STEP
            }
            if (out.size <= 2) return null
            val window = (STRETCH_LENGTH / STEP).toInt()
            var worst: Stretch? = null
            var best: Stretch? = null
            if (out.size > window) {
                val stretches = (0 until out.size - window).map { Stretch(out[it].distance, out[it + window].distance, out[it + window].gap - out[it].gap) }
                worst = stretches.maxByOrNull { it.change }?.takeIf { it.change >= MIN_CHANGE }
                best = stretches.minByOrNull { it.change }?.takeIf { it.change <= -MIN_CHANGE }
            }
            return RunDuel(out, worst, best, stopped(run, a, from, to), stopped(other, b, from, to))
        }

        private fun value(p: List<Progress>, along: Double, i: IntArray): Progress? {
            while (i[0] + 1 < p.size && p[i[0] + 1].along < along) i[0] += 1
            if (i[0] + 1 >= p.size) return p.lastOrNull()?.takeIf { it.along >= along - 1 }
            val a = p[i[0]]; val b = p[i[0] + 1]
            val f = min(max((along - a.along) / (b.along - a.along), 0.0), 1.0)
            return Progress(along, a.time + (b.time - a.time) * f, a.speed + (b.speed - a.speed) * f)
        }

        private fun stopped(points: List<TrackPoint>, p: List<Progress>, from: Double, to: Double): Double {
            val t0 = p.lastOrNull { it.along <= from }?.time ?: p.firstOrNull()?.time ?: return 0.0
            val t1 = p.firstOrNull { it.along >= to }?.time ?: p.lastOrNull()?.time ?: return 0.0
            var sum = 0.0
            for (k in 0 until points.size - 1) {
                val t = points[k].timestamp
                if (t >= t0 && t < t1 && points[k].speed < SegmentTuning.standard.stationarySpeed) sum += points[k + 1].timestamp - t
            }
            return sum
        }
    }

    /** Geglättete Spur ohne Schwünge, alle 10 m ein Punkt. */
    class CenterLine private constructor(private val projection: LocalProjection, private val line: List<Planar>, private val along: List<Double>) {
        /** Fortschritt einer Fahrt. Sucht nur in der Nähe der letzten Stelle, damit Kehren und Kreuzungen nicht springen. */
        fun progress(points: List<TrackPoint>): List<Progress> {
            val out = mutableListOf<Progress>()
            var at: Int? = null
            for (p in points) {
                val q = projection.project(p.coordinate)
                val range = at?.let { max(0, it - 5) until min(line.size - 1, it + 30) } ?: (0 until line.size - 1)
                var bestOffset = MAX_OFFSET; var bestAlong = 0.0; var bestI = -1
                for (i in range) {
                    val a = line[i]; val b = line[i + 1]
                    val dx = b.east - a.east; val dy = b.north - a.north; val length = along[i + 1] - along[i]
                    val t = max(0.0, min(1.0, ((q.east - a.east) * dx + (q.north - a.north) * dy) / (length * length)))
                    val offset = hypot(a.east + t * dx - q.east, a.north + t * dy - q.north)
                    if (offset < bestOffset) { bestOffset = offset; bestAlong = along[i] + t * length; bestI = i }
                }
                if (bestI < 0) continue
                at = bestI
                if (out.lastOrNull()?.let { bestAlong > it.along + 0.5 } != false) out += Progress(bestAlong, p.timestamp, p.speed)
            }
            return out
        }

        val length: Double get() = along.last()

        companion object {
            /** Eine fertige Linie ohne Glättung, z. B. die einer Piste; null ohne brauchbare Linie. */
            fun along(points: List<com.greg.skitracker.core.domain.GeoPoint>): CenterLine? {
                val projection = LocalProjection(points.firstOrNull() ?: return null)
                val line = mutableListOf<Planar>(); val along = mutableListOf<Double>()
                for (p in points) {
                    val q = projection.project(p)
                    val last = line.lastOrNull()
                    if (last == null) along += 0.0 else {
                        val d = hypot(q.east - last.east, q.north - last.north)
                        if (d < 1) continue
                        along += along.last() + d
                    }
                    line += q
                }
                return if (line.size > 5) CenterLine(projection, line, along) else null
            }

            /** Halbe Breite der Glättung in gefahrener Strecke, m: länger als ein weiter Schwung. */
            const val SMOOTHING = 60.0

            fun of(points: List<TrackPoint>): CenterLine? {
                val first = points.firstOrNull() ?: return null
                val projection = LocalProjection(first.coordinate)
                val xy = points.map { projection.project(it.coordinate) }
                val s = DoubleArray(xy.size)
                for (i in 1 until xy.size) s[i] = s[i - 1] + hypot(xy[i].east - xy[i - 1].east, xy[i].north - xy[i - 1].north)
                val total = s.last()
                var lo = 0; var hi = 0; var east = 0.0; var north = 0.0
                val line = mutableListOf<Planar>(); val along = mutableListOf<Double>()
                for (i in xy.indices) {
                    // Am Rand schmaler, damit Anfang und Ende stehen bleiben.
                    val w = minOf(SMOOTHING, s[i], total - s[i])
                    while (hi < xy.size && s[hi] <= s[i] + w) { east += xy[hi].east; north += xy[hi].north; hi += 1 }
                    while (lo > 0 && s[lo - 1] >= s[i] - w) { lo -= 1; east += xy[lo].east; north += xy[lo].north }
                    while (s[lo] < s[i] - w) { east -= xy[lo].east; north -= xy[lo].north; lo += 1 }
                    while (hi - 1 > i && s[hi - 1] > s[i] + w) { hi -= 1; east -= xy[hi].east; north -= xy[hi].north }
                    val n = (hi - lo).toDouble()
                    val p = Planar(east / n, north / n)
                    val last = line.lastOrNull()
                    if (last != null) {
                        val d = hypot(p.east - last.east, p.north - last.north)
                        if (d < 10) continue
                        along += along.last() + d
                    } else along += 0.0
                    line += p
                }
                return if (line.size > 5) CenterLine(projection, line, along) else null
            }
        }
    }
}

/** Punkte vom ersten bis zum letzten Teil auf diesem Element (`groupKey`). */
fun Segment.points(key: String, points: List<TrackPoint>): List<TrackPoint>? {
    val parts = (matches ?: emptyList()).filter { it.key == key }
    val a = parts.minOfOrNull { it.startIndex } ?: return null
    val b = parts.maxOfOrNull { it.endIndex } ?: return null
    if (a < 0 || a >= b || b >= points.size) return null
    return points.subList(a, b + 1)
}
