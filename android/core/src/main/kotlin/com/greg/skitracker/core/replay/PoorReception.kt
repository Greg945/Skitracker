package com.greg.skitracker.core.replay

import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.sensors.SensorEvent
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Härtetest (wie `PoorReception.swift`, iOS 4.69): macht aus einem Replay einen Tag mit schlechtem Empfang. Der Fehler wandert langsam wie
 * bei echter Abschattung (tief in der Jacke, Gondel, Wald) statt von Punkt zu Punkt zu springen, und das GPS meldet eine passend schlechte
 * Genauigkeit. Gleicher `seed`, gleicher Tag.
 */
data class PoorReception(
    /** Mittlerer Lagefehler, m (1 σ, beide Richtungen zusammen). */
    val error: Double,
    /** Gemeldete Genauigkeit, m; schwankt gleichmäßig zwischen beiden Werten. */
    val best: Double,
    val worst: Double,
    /** Fehler des Doppler-Tempos, m/s (1 σ). */
    val speedError: Double,
    /** So schnell vergisst der Fehler seinen Stand, s. */
    val correlation: Double = 20.0,
) {
    val title: String get() = if (best == worst) "${best.toInt()} m" else "${best.toInt()}–${worst.toInt()} m"

    fun apply(log: ReplayLog, seed: Long): ReplayLog {
        val random = Random(seed)
        var east = 0.0
        var north = 0.0
        var up = 0.0
        var last: Time? = null
        var count = 0
        return log.copy(entries = log.entries.map { entry ->
            val r = (entry.event as? SensorEvent.Location)?.reading?.takeIf { it.horizontalAccuracy >= 0 } ?: return@map entry
            val keep = exp(-max(0.0, last?.let { r.timestamp - it } ?: 1.0) / correlation)
            val fresh = error / sqrt(2.0) * sqrt(1 - keep * keep)
            last = r.timestamp
            east = east * keep + random.gauss() * fresh
            north = north * keep + random.gauss() * fresh
            up = up * keep + random.gauss() * fresh * 1.5   // Höhe ist beim GPS rund 1,5-mal so ungenau
            val middle = (best + worst) / 2
            val accuracy = middle + (worst - middle) * sin(count / 40.0)
            count += 1
            val speed = r.speed?.takeIf { it >= 0 }
            entry.copy(event = SensorEvent.Location(r.copy(
                coordinate = LocalProjection(r.coordinate).unproject(east, north),
                horizontalAccuracy = max(r.horizontalAccuracy, accuracy),
                altitude = r.altitude?.let { it + up },
                verticalAccuracy = r.verticalAccuracy?.let { max(it, accuracy * 1.3) },
                speed = speed?.let { max(0.0, it + random.gauss() * speedError) } ?: r.speed,
                speedAccuracy = if (speed != null) max(r.speedAccuracy ?: 0.0, speedError) else r.speedAccuracy,
            )))
        })
    }

    /** Wiederholbarer Zufall (SplitMix64). */
    private class Random(private var state: Long) {
        private fun uniform(): Double {
            state += -0x61c8864680b583ebL
            var z = state
            z = (z xor (z ushr 30)) * -0x40a7b892e31b1a47L
            z = (z xor (z ushr 27)) * -0x6b2fb644ecceee15L
            return ((z xor (z ushr 31)) ushr 11).toDouble() / (1L shl 53)
        }

        fun gauss(): Double = sqrt(-2 * ln(max(uniform(), 1e-12))).let { it * cos(2 * PI * uniform()) }
    }

    /** Ergebnis einer Stufe über mehrere Durchläufe mit anderem Zufall. */
    data class Hardness(
        val level: PoorReception,
        val outcomes: List<ReplayCheck.Outcome>,
        /** Durchläufe mit genau gleich vielen Abfahrten und Liftfahrten. */
        val exact: Int,
        /** Mittlere Abweichung (Anteil). */
        val distance: Double,
        val descent: Double,
    )

    companion object {
        val levels = listOf(
            PoorReception(15.0, 20.0, 20.0, 0.6),
            PoorReception(20.0, 28.0, 28.0, 1.0),
            PoorReception(20.0, 15.0, 45.0, 1.0),
            PoorReception(30.0, 40.0, 40.0, 1.5),
        )
    }
}

/** Schwerster Fall: ohne Barometer. Verglichen wird mit den Sollwerten, bei eigenen Tagen mit der ungestörten Auswertung [normal]. */
fun ReplayCheck.hardness(log: ReplayLog, normal: ReplayCheck.Outcome, level: PoorReception, passes: Int = 3): PoorReception.Hardness {
    val e = log.header.expected
    val outcomes = (1..passes).map { run(level.apply(log, it.toLong()), usesBarometer = false) }
    fun deviation(target: Double, value: (ReplayCheck.Outcome) -> Double) =
        if (target > 0 && outcomes.isNotEmpty()) outcomes.map { abs(value(it) / target - 1) }.average() else 0.0
    return PoorReception.Hardness(
        level, outcomes,
        exact = outcomes.count { it.runs == (e?.runs ?: normal.runs) && it.lifts == (e?.lifts ?: normal.lifts) },
        distance = deviation(e?.distance ?: normal.distance) { it.distance },
        descent = deviation(e?.descent ?: normal.descent) { it.descent },
    )
}
