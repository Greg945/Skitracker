package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Nachträgliche Prüfung des Barometers über den ganzen Tag (nicht-kausal, Fenster um jeden Punkt). Wo das Barometer
 * unplausibel war oder die Höhe live schon aus dem GPS kam, wird sie aus der geglätteten GPS-Höhe neu gerechnet und
 * an den Rändern stetig angeschlossen. Braucht rohe GPS-Höhen in den Punkten (Codec v4/v5). Rein und idempotent.
 * Gegenstück zu `VerticalReanalysis.swift`.
 */
object VerticalReanalysis {
    /** Zeitraum, in dem die Höhe nicht vom Barometer kommt. */
    @Serializable
    data class Span(val start: Time, val end: Time, val slope: Double? = null, val noBarometer: Boolean = false)

    data class Result(val points: List<TrackPoint>, val spans: List<Span>, val corrected: Boolean)

    const val REANALYSIS_RESIDUAL_MARGIN = 1.5
    const val SMOOTHING_HALF_WIDTH = 10.0

    /** [checksBarometer] false: nur Strecken glätten, die live schon aus dem GPS kamen (schnell, für die Live-Anzeige). */
    fun analyze(input: List<TrackPoint>, tuning: VerticalTuning = VerticalTuning.standard, checksBarometer: Boolean = true): Result {
        val points = input.toMutableList()
        // Wo die Höhe live aus dem GPS kam, zählen wie dort auch ungenaue Fixes (Handy ohne Barometer)
        val fixes = points.indices.filter {
            val p = points[it]
            p.gpsAltitude != null && (
                tuning.isReliable(p.gpsVerticalAccuracy) ||
                    p.altitudeSource == AltitudeSource.GPS && tuning.usableAccuracy(p.gpsVerticalAccuracy) != null
                )
        }
        if (fixes.size < tuning.referenceFixes) return Result(points, spans(points, emptyMap(), tuning), false)
        val times = fixes.map { points[it].timestamp }
        val (reference, counts) = medianReference(fixes.map { points[it].gpsAltitude!! }, times, tuning)
        val smooth = movingAverage(reference, times, SMOOTHING_HALF_WIDTH)

        fun gps(t: Double): Double {
            var a = 0
            var b = times.size
            while (a < b) { val m = (a + b) / 2; if (times[m] < t) a = m + 1 else b = m }
            if (a >= times.size) return smooth.last()
            if (a == 0) return smooth[0]
            val f = (t - times[a - 1]) / max(times[a] - times[a - 1], 1e-6)
            return smooth[a - 1] + (smooth[a] - smooth[a - 1]) * f
        }

        val flag = if (checksBarometer) implausibleBarometer(points, fixes, times, reference, counts, tuning) else BooleanArray(points.size)

        val replace = BooleanArray(points.size)
        var i = 0
        while (i < points.size) {
            if (points[i].altitudeSource != AltitudeSource.GPS) { i++; continue }
            var j = i
            while (j + 1 < points.size && points[j + 1].altitudeSource == AltitudeSource.GPS) j++
            if (points[j].timestamp - points[i].timestamp >= tuning.minImplausibleDuration || (i == 0 && j == points.size - 1)) {
                for (m in i..j) replace[m] = true
            }
            i = j + 1
        }
        val slopes = mutableMapOf<Int, Double>()
        i = 0
        while (i < points.size) {
            if (!flag[i]) { i++; continue }
            var j = i
            while (j + 1 < points.size && flag[j + 1]) j++
            if (points[j].timestamp - points[i].timestamp >= tuning.minImplausibleDuration) {
                for (m in i..j) replace[m] = true
                val inSpan = fixes.indices.filter { fixes[it] in i..j }
                val loose = tuning.copy(minReferenceSwing = 0.0, minCheckSpan = 0.0, minSignalToNoise = 0.0)
                BaroCheck.evaluate(
                    inSpan.map { times[it] }, inSpan.map { reference[it] }, inSpan.map { points[fixes[it]].altitude }, loose,
                )?.slope?.let { slopes[i] = it }
            }
            i = j + 1
        }

        var corrected = false
        i = 0
        while (i < points.size) {
            if (!replace[i]) { i++; continue }
            var j = i
            while (j + 1 < points.size && replace[j + 1]) j++
            val ta = points[i].timestamp
            val tb = points[j].timestamp
            val d0 = if (i > 0) points[i - 1].altitude - gps(points[i - 1].timestamp) else null
            val d1 = if (j + 1 < points.size) points[j + 1].altitude - gps(points[j + 1].timestamp) else null
            val a = d0 ?: d1 ?: 0.0
            val b = d1 ?: d0 ?: 0.0
            for (m in i..j) {
                val t = points[m].timestamp
                val f = if (tb > ta) (t - ta) / (tb - ta) else 0.0
                val h = gps(t) + a + (b - a) * f
                if (abs(h - points[m].altitude) > 0.01) corrected = true
                points[m] = points[m].copy(altitude = h, altitudeSource = AltitudeSource.GPS)
            }
            i = j + 1
        }
        return Result(points, spans(points, slopes, tuning), corrected)
    }

    /** Zentrierter Median über bis zu `referenceFixes` Werte innerhalb ±`maxReferenceSpan`/2; dazu die Anzahl je Wert. */
    fun medianReference(values: List<Double>, times: List<Double>, tuning: VerticalTuning): kotlin.Pair<List<Double>, List<Int>> {
        val half = tuning.referenceFixes / 2
        val span = tuning.maxReferenceSpan / 2
        val out = ArrayList<Double>(values.size)
        val counts = ArrayList<Int>(values.size)
        for (k in values.indices) {
            var lo = max(0, k - half)
            var hi = min(values.size - 1, k + half)
            while (lo < k && times[k] - times[lo] > span) lo++
            while (hi > k && times[hi] - times[k] > span) hi--
            out.add(VerticalEstimator.median(values.subList(lo, hi + 1)))
            counts.add(hi - lo + 1)
        }
        return out to counts
    }

    /** Gleitendes Mittel über ±`half` Sekunden. */
    fun movingAverage(values: List<Double>, times: List<Double>, half: Double): List<Double> {
        val out = DoubleArray(values.size)
        var lo = 0
        var hi = 0
        var sum = 0.0
        for (k in values.indices) {
            while (hi < values.size && times[hi] <= times[k] + half) { sum += values[hi]; hi++ }
            while (times[lo] < times[k] - half) { sum -= values[lo]; lo++ }
            out[k] = sum / (hi - lo)
        }
        return out.toList()
    }

    private fun implausibleBarometer(
        points: List<TrackPoint>, fixes: List<Int>, times: List<Double>, reference: List<Double>, counts: List<Int>,
        tuning: VerticalTuning,
    ): BooleanArray {
        val flag = BooleanArray(points.size)
        val baro = fixes.indices.filter {
            points[fixes[it]].altitudeSource == AltitudeSource.BAROMETER && tuning.isMoving(points[fixes[it]].speed) &&
                counts[it] >= tuning.minReferenceFixes
        }
        val accuracy = fixes.map { points[it].gpsVerticalAccuracy ?: tuning.maxVerticalAccuracy }
        val verdict = arrayOfNulls<Boolean>(fixes.size)
        val w = tuning.checkWindow / 2
        var lo = 0
        var hi = 0
        for (k in baro) {
            val t = times[k]
            while (lo < baro.size && times[baro[lo]] < t - w) lo++
            while (hi + 1 < baro.size && times[baro[hi + 1]] <= t + w) hi++
            val window = baro.subList(lo, hi + 1)
            val noise = tuning.referenceNoise(
                window.map { accuracy[it] },
                VerticalEstimator.median(window.map { counts[it].toDouble() }).roundToInt(),
            )
            val check = BaroCheck.evaluate(
                window.map { times[it] }, window.map { reference[it] }, window.map { points[fixes[it]].altitude }, tuning, noise,
            ) ?: continue
            verdict[k] = check.isImplausible(tuning, REANALYSIS_RESIDUAL_MARGIN)
        }
        val known = baro.filter { verdict[it] != null }
        if (known.isEmpty()) return flag
        var ki = 0
        for (k in fixes.indices) {
            if (points[fixes[k]].altitudeSource != AltitudeSource.BAROMETER) continue
            while (ki + 1 < known.size && abs(times[known[ki + 1]] - times[k]) <= abs(times[known[ki]] - times[k])) ki++
            flag[fixes[k]] = verdict[known[ki]] ?: false
        }
        var last = false
        for (i in points.indices) {
            if (points[i].altitudeSource != AltitudeSource.BAROMETER) continue
            if (points[i].gpsAltitude != null && tuning.isReliable(points[i].gpsVerticalAccuracy)) last = flag[i] else flag[i] = last
        }
        return flag
    }

    private fun spans(points: List<TrackPoint>, slopes: Map<Int, Double>, tuning: VerticalTuning): List<Span> {
        if (points.none { it.altitudeSource != null }) return emptyList()
        val anyBarometer = points.any { it.altitudeSource == AltitudeSource.BAROMETER } || slopes.isNotEmpty()
        val out = mutableListOf<Span>()
        var i = 0
        while (i < points.size) {
            if (points[i].altitudeSource != AltitudeSource.GPS) { i++; continue }
            var j = i
            var slope = slopes[i]
            while (j + 1 < points.size && points[j + 1].altitudeSource == AltitudeSource.GPS) {
                j++
                if (slope == null) slope = slopes[j]
            }
            if (points[j].timestamp - points[i].timestamp >= tuning.minImplausibleDuration) {
                out.add(Span(points[i].timestamp, points[j].timestamp, slope, !anyBarometer))
            }
            i = j + 1
        }
        return out
    }
}
