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

    /** Stütze der GPS-Höhe durch das Geländemodell: Auf Ski steht man auf dem Schnee, dort ist die Geländehöhe genauer als das GPS. */
    data class TerrainTuning(
        /** Höhe des Handys über dem Gelände, m. */
        val phoneHeight: Double = 1.0,
        /** Nur Fixes mit so genauer Lage (m): Am Hang wird aus einem Fehler in der Lage einer in der Höhe. */
        val maxHorizontalAccuracy: Double = 15.0,
        /** Schnelleres Steigen (m/s) ist ein Lift, der über dem Boden hängt. */
        val maxClimb: Double = 0.3,
        /** So weit darf der Unterschied zum GPS vom üblichen des Tages abweichen, m (Gondel ins Tal, Brücke, Tunnel). */
        val maxDeviation: Double = 20.0,
        /** Größer ist der übliche Unterschied nie, sonst passt das Modell nicht zur Aufnahme, m. */
        val maxOffset: Double = 30.0,
        /** Mindestens dieser Anteil der Fixes muss zum Gelände passen. */
        val minAgreement: Double = 0.6,
        /** Halbe Breite des Mittels über den Unterschied, s. */
        val halfWidth: Double = 60.0,
        /** So viele Fixes braucht ein Mittelwert. */
        val minFixes: Int = 5,
        /** Ab dieser gemeldeten Höhengenauigkeit (m) zählt das Gelände mit ([groundedHeights]), ab der zweiten voll. */
        val poorAccuracyFrom: Double = 35.0,
        val poorAccuracyFull: Double = 50.0,
        /** Fehler der Geländehöhe: fester Teil (Lift über dem Boden), m, und je Meter Lagefehler (Hangneigung). */
        val groundError: Double = 6.0,
        val groundErrorPerMeter: Double = 0.3,
        /** Der mittlere Unterschied Gelände–GPS (Median) darf höchstens so groß sein wie dieses Vielfache der gemeldeten Genauigkeit,
         *  sonst passt das Modell nicht zur Aufnahme. */
        val maxPoorDeviation: Double = 1.2,
    )

    /**
     * Bei sehr ungenauer GPS-Höhe die Geländehöhe unter dem Ort dazunehmen, gewichtet nach den Fehlern beider. Ein Lift hängt zwar
     * darüber, aber viel weniger, als die GPS-Höhe dann wandert. Bei gutem Empfang ändert sich nichts.
     */
    fun groundedHeights(
        heights: List<Double>, points: List<TrackPoint>, fixes: List<Int>, times: List<Double>,
        terrain: com.greg.skitracker.core.geo.ElevationModel, tuning: TerrainTuning = TerrainTuning(),
    ): List<Double> {
        val out = heights.toMutableList()
        val deviations = mutableListOf<Double>()
        val accuracies = mutableListOf<Double>()
        for (k in fixes.indices) {
            val p = points[fixes[k]]
            val accuracy = p.gpsVerticalAccuracy ?: continue
            if (accuracy <= tuning.poorAccuracyFrom || p.horizontalAccuracy < 0) continue
            val ground = terrain.elevation(p.coordinate.latitude, p.coordinate.longitude) ?: continue
            val error = tuning.groundError + tuning.groundErrorPerMeter * p.horizontalAccuracy
            val share = min((accuracy - tuning.poorAccuracyFrom) / (tuning.poorAccuracyFull - tuning.poorAccuracyFrom), 1.0) *
                accuracy * accuracy / (accuracy * accuracy + error * error)
            out[k] += share * (ground + tuning.phoneHeight - heights[k])
            deviations += abs(ground + tuning.phoneHeight - heights[k])
            accuracies += accuracy
        }
        if (deviations.isEmpty() || VerticalEstimator.median(deviations) > tuning.maxPoorDeviation * VerticalEstimator.median(accuracies)) return heights
        return movingAverage(out, times, SMOOTHING_HALF_WIDTH)
    }

    /** Unterschied Gelände minus GPS je Fix, geglättet und über Liftfahrten linear verbunden; null = Gelände passt nicht (wie iOS 4.18). */
    fun terrainOffset(
        points: List<TrackPoint>, fixes: List<Int>, times: List<Double>, heights: List<Double>,
        terrain: com.greg.skitracker.core.geo.ElevationModel, tuning: TerrainTuning = TerrainTuning(),
    ): List<Double>? {
        val t = mutableListOf<Double>()
        val d = mutableListOf<Double>()
        var lo = 0
        var hi = 0
        for (k in fixes.indices) {
            while (times[lo] < times[k] - 15) lo++
            while (hi + 1 < times.size && times[hi + 1] <= times[k] + 15) hi++
            val p = points[fixes[k]]
            if (p.horizontalAccuracy < 0 || p.horizontalAccuracy > tuning.maxHorizontalAccuracy) continue
            if (hi <= lo || (heights[hi] - heights[lo]) / (times[hi] - times[lo]) > tuning.maxClimb) continue
            val ground = terrain.elevation(p.coordinate.latitude, p.coordinate.longitude) ?: continue
            t += times[k]
            d += ground + tuning.phoneHeight - heights[k]
        }
        if (d.size < 30) return null
        val usual = VerticalEstimator.median(d)
        val fits = d.indices.filter { kotlin.math.abs(d[it] - usual) <= tuning.maxDeviation }
        if (kotlin.math.abs(usual) > tuning.maxOffset || fits.size < tuning.minAgreement * d.size) return null
        val ft = fits.map { t[it] }
        val mean = movingAverage(fits.map { d[it] }, ft, tuning.halfWidth)
        // Einzelne Fixes ohne Nachbarn (Halt mitten im Lift) sagen zu wenig
        val anchors = mutableListOf<kotlin.Pair<Double, Double>>()
        lo = 0; hi = 0
        for (k in ft.indices) {
            while (ft[lo] < ft[k] - tuning.halfWidth) lo++
            while (hi + 1 < ft.size && ft[hi + 1] <= ft[k] + tuning.halfWidth) hi++
            if (hi - lo + 1 >= tuning.minFixes) anchors += ft[k] to mean[k]
        }
        val first = anchors.firstOrNull() ?: return null
        val last = anchors.last()
        var a = 0
        return times.map { time ->
            when {
                time <= first.first -> first.second
                time >= last.first -> last.second
                else -> {
                    while (anchors[a + 1].first < time) a++
                    val p = anchors[a]; val q = anchors[a + 1]
                    p.second + (q.second - p.second) * (time - p.first) / max(q.first - p.first, 1e-6)
                }
            }
        }
    }

    /**
     * [terrain]: Geländemodell, stützt die GPS-Höhe ([terrainOffset]). [checksBarometer] false: nur Strecken glätten, die live
     * schon aus dem GPS kamen (schnell, für die Live-Anzeige).
     */
    fun analyze(
        input: List<TrackPoint>, tuning: VerticalTuning = VerticalTuning.standard, checksBarometer: Boolean = true,
        terrain: com.greg.skitracker.core.geo.ElevationModel? = null,
    ): Result {
        val points = input.toMutableList()
        // Wo die Höhe live aus dem GPS kam, zählen wie dort auch ungenaue Fixes (Handy ohne Barometer)
        val fixes = points.indices.filter {
            val p = points[it]
            p.gpsAltitude != null && (
                tuning.isReliable(p.gpsVerticalAccuracy) ||
                    p.altitudeSource == AltitudeSource.GPS && (
                        tuning.usableAccuracy(p.gpsVerticalAccuracy) != null ||
                            // Noch ungenauer: geglättet immer noch viel besser als eine stehende Höhe
                            (p.gpsVerticalAccuracy ?: 0.0) > 0
                        )
                )
        }
        if (fixes.size < tuning.referenceFixes) return Result(points, spans(points, emptyMap(), tuning), false)
        val times = fixes.map { points[it].timestamp }
        val heights = plausibleHeights(points, tuning)
        val (reference, counts) = medianReference(fixes.map { heights[it] ?: points[it].gpsAltitude!! }, times, tuning)
        var smooth = movingAverage(reference, times, SMOOTHING_HALF_WIDTH)
        if (terrain != null) smooth = groundedHeights(smooth, points, fixes, times, terrain)
        // Immer aus den rohen GPS-Höhen gerechnet, deshalb kommt beim zweiten Mal dasselbe heraus
        if (terrain != null) terrainOffset(points, fixes, times, smooth, terrain)?.let { offset -> smooth = smooth.mapIndexed { k, v -> v + offset[k] } }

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

    /** Längster Ausflug der GPS-Höhe, der noch als Messfehler herausgerechnet wird, s. */
    const val MAX_JUMP_DURATION = 300.0

    /** GPS-Höhe je Punkt ohne unmögliche Sprünge ([withoutJumps]), aus allen brauchbaren Fixes; andere Punkte fehlen. */
    private fun plausibleHeights(points: List<TrackPoint>, tuning: VerticalTuning): Map<Int, Double> {
        val usable = points.indices.filter { points[it].gpsAltitude != null && tuning.usableAccuracy(points[it].gpsVerticalAccuracy) != null }
        val heights = withoutJumps(
            usable.map { points[it].gpsAltitude!! }, usable.map { points[it].timestamp }, usable.map { points[it].gpsVerticalAccuracy }, tuning,
        )
        return usable.zip(heights).toMap()
    }

    /**
     * Springt die GPS-Höhe unmöglich schnell weg und später ebenso wieder zurück, war sie dazwischen verschoben: Der Versatz wird
     * abgezogen, der Verlauf bleibt. Ein Sprung ohne Rückweg bleibt stehen, dort weiß man nicht, welche Seite stimmt.
     */
    fun withoutJumps(values: List<Double>, times: List<Double>, accuracies: List<Double?>, tuning: VerticalTuning): List<Double> {
        fun accuracy(k: Int) = accuracies[k] ?: tuning.unknownVerticalAccuracy
        class Jump(val index: Int, val height: Double, val allowed: Double)
        val jumps = (1 until values.size).mapNotNull { k ->
            val dt = times[k] - times[k - 1]
            val allowed = tuning.allowedChange(dt, accuracy(k - 1), accuracy(k))
            val height = values[k] - values[k - 1]
            if (abs(height) > allowed) Jump(k, height, allowed) else null
        }
        if (jumps.size < 2) return values
        val out = values.toMutableList()
        var i = 0
        while (i < jumps.size) {
            val a = jumps[i]
            val j = (i + 1 until jumps.size).firstOrNull {
                val b = jumps[it]
                times[b.index] - times[a.index] <= MAX_JUMP_DURATION && abs(a.height + b.height) <= max(a.allowed, b.allowed)
            }
            if (j == null) { i++; continue }
            val b = jumps[j]
            val span = max(times[b.index] - times[a.index], 1e-6)
            for (k in a.index until b.index) out[k] -= a.height + (-b.height - a.height) * (times[k] - times[a.index]) / span
            i = j + 1
        }
        return out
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
