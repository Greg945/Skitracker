package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint

/**
 * Gegenprobe für die Spitze einer Abfahrt (wie iOS 4.33): Das Tempo misst der GPS-Empfänger über die Frequenzverschiebung (Doppler),
 * die Orte über die Laufzeit der Signale. Passen in den Sekunden um die Spitze beide zusammen, war sie sehr wahrscheinlich echt.
 * Rechnet nur aus gespeicherten Punkten. Grenze: Ausreißer von 30 km/h über 3 s fallen immer auf, von 20 km/h meist, darunter kaum.
 */
data class TopSpeedCheck(
    /** Nummer der Abfahrt am Tag, ab 1. */
    val number: Int,
    val topSpeed: Double,
    val time: Time? = null,
    /** Mittleres Tempo im Fenster nach Doppler und nach den Orten, m/s. */
    val doppler: Double? = null,
    val positions: Double? = null,
    val verdict: Verdict = Verdict.UNKNOWN,
) {
    data class Tuning(
        /** Halbe Breite des Fensters, s. Kürzer überwiegt das Rauschen der Orte, länger verschwindet ein Ausreißer im Mittel. */
        val halfWindow: Double = 3.0,
        /** So viele Punkte braucht das Fenster. */
        val minPoints: Int = 5,
        /** Größter Abstand zweier Punkte darin, s. */
        val maxStep: Double = 2.5,
        /** Abweichung, die immer erlaubt ist, m/s (in den Replays höchstens 1,3). */
        val tolerance: Double = 2.2,
        /** Bei ungenauem GPS mehr: Genauigkeit (m) geteilt durch diese Zeit (s). */
        val accuracyTime: Double = 4.0,
    )

    enum class Verdict {
        /** Beide Messungen passen zusammen. */
        CONFIRMED,
        /** Das Tempo liegt deutlich über dem, was die Orte hergeben. */
        TOO_FAST,
        /** Die Orte springen: Das Tempo ist eher richtig als die Strecke. */
        TOO_SLOW,
        /** Zu wenige Punkte um die Spitze. */
        UNKNOWN,
    }

    companion object {
        fun all(points: List<TrackPoint>, segments: List<Segment>, tuning: Tuning = Tuning()): List<TopSpeedCheck> =
            segments.filter { it.kind == SegmentKind.RUN }.mapIndexed { i, run -> check(run, i + 1, points, tuning) }

        fun check(run: Segment, number: Int, points: List<TrackPoint>, tuning: Tuning = Tuning()): TopSpeedCheck {
            val out = TopSpeedCheck(number, run.maxSpeed)
            if (run.startIndex < 0 || run.startIndex > run.endIndex || run.endIndex >= points.size) return out
            val top = SpeedHeatmap.indexOfTopSpeed(run.maxSpeed, points.subList(run.startIndex, run.endIndex + 1)) ?: return out
            val center = run.startIndex + top
            val time = points[center].timestamp
            val timed = out.copy(time = time)
            var a = center; var b = center
            while (a > 0 && time - points[a - 1].timestamp <= tuning.halfWindow) a--
            while (b < points.size - 1 && points[b + 1].timestamp - time <= tuning.halfWindow) b++
            if (b - a + 1 < tuning.minPoints) return timed
            var way = 0.0; var driven = 0.0
            for (i in a until b) {
                val dt = points[i + 1].timestamp - points[i].timestamp
                if (dt > tuning.maxStep) return timed
                way += GeoMath.distance(points[i].coordinate, points[i + 1].coordinate)
                driven += (points[i].speed + points[i + 1].speed) / 2 * dt
            }
            val duration = points[b].timestamp - points[a].timestamp
            if (duration <= 0) return timed
            val doppler = driven / duration; val positions = way / duration
            val accuracy = (a..b).map { points[it].horizontalAccuracy }.sorted()[(b - a + 1) / 2]
            val allowed = maxOf(tuning.tolerance, accuracy / tuning.accuracyTime)
            val verdict = when {
                doppler - positions > allowed -> Verdict.TOO_FAST
                positions - doppler > allowed -> Verdict.TOO_SLOW
                else -> Verdict.CONFIRMED
            }
            return timed.copy(doppler = doppler, positions = positions, verdict = verdict)
        }
    }
}
