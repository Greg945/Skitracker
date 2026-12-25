package com.greg.skitracker.core.replay

import com.greg.skitracker.core.tracking.DayAnalyzer
import com.greg.skitracker.core.tracking.DaySummary
import com.greg.skitracker.core.tracking.TrackingEngine
import com.greg.skitracker.core.tracking.TrackingTuning
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Selbsttest (wie iOS 4.50): schickt ein Replay durch dieselbe Kette wie ein Skitag (Engine, Erkennung, Zuordnung) und vergleicht
 * mit den Sollwerten. Nichts wird gespeichert.
 */
class ReplayCheck(private val analyzer: DayAnalyzer, private val tuning: Tuning = Tuning()) {
    data class Outcome(
        val runs: Int = 0,
        val lifts: Int = 0,
        /** Abfahrten mit erkannter Piste. */
        val matchedRuns: Int = 0,
        val distance: Double = 0.0,
        /** Alle Höhenmeter bergab, wie in den Sollwerten. Der Verlauf zeigt nur die der Abfahrten, ohne das Schieben zum Lift (rund 2 % weniger). */
        val descent: Double = 0.0,
        val maxSpeed: Double = 0.0,
        val points: Int = 0,
        /** Verworfene GPS-Messungen. */
        val rejected: Int = 0,
        /** Rechenzeit, s. */
        val seconds: Double = 0.0,
    )

    data class Tuning(
        /** Erlaubte Abweichung der Tagesstrecke. */
        val distance: Double = 0.03,
        /** Erlaubte Abweichung der Höhenmeter bergab. */
        val descent: Double = 0.02,
        /** Erlaubte Abweichung des Höchsttempos, m/s. Etwas zu niedrig ist normal: Es zählen drei Messungen in Folge. */
        val maxSpeed: Double = 1.5,
    )

    fun run(log: ReplayLog, usesBarometer: Boolean): Outcome {
        val start = System.nanoTime()
        val settings = TrackingTuning.standard.let { it.copy(vertical = it.vertical.copy(usesBarometer = usesBarometer)) }
        val engine = TrackingEngine(settings)
        for (entry in log.entries) engine.process(entry.event)
        val points = engine.drainPoints()
        val result = analyzer.analyze(points)
        val summary = DaySummary(result.segments)
        return Outcome(
            runs = summary.runs.size, lifts = summary.lifts.size, matchedRuns = summary.runs.count { it.primaryKey != null },
            distance = engine.metrics.distance, descent = result.correctedElevation?.second ?: engine.metrics.descent, maxSpeed = engine.metrics.maxSpeed,
            points = points.size, rejected = engine.metrics.rejectedCount, seconds = (System.nanoTime() - start) / 1e9,
        )
    }

    /** Was nicht zu den Sollwerten passt; leer = alles gut. */
    fun problems(o: Outcome, e: ReplayLog.Expected): List<String> = buildList {
        if (o.runs != e.runs) add("${o.runs} statt ${e.runs} Abfahrten")
        if (o.lifts != e.lifts) add("${o.lifts} statt ${e.lifts} Liftfahrten")
        if (e.distance > 0 && abs(o.distance / e.distance - 1) > tuning.distance) add("Strecke ${percent(o.distance / e.distance - 1)}")
        if (e.descent > 0 && abs(o.descent / e.descent - 1) > tuning.descent) add("Höhenmeter ${percent(o.descent / e.descent - 1)}")
        if (abs(o.maxSpeed - e.maxSpeed) > tuning.maxSpeed) add("Höchsttempo ${(o.maxSpeed * 3.6).roundToInt()} statt ${(e.maxSpeed * 3.6).roundToInt()} km/h")
    }

    companion object {
        fun percent(v: Double): String = String.format(Locale.GERMANY, "%+.1f %%", v * 100)
    }
}
