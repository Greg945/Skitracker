package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.tracking.isDownhillRide
import kotlin.math.roundToInt

/** Kurze Ansage im Lift über die Abfahrt davor (wie iOS 4.31). Nur Text und Regel, sprechen tut die App. */
data class RunAnnouncement(
    /** Beginn der Abfahrt, damit jede nur einmal angesagt wird. */
    val start: Time,
    val text: String,
) {
    data class Tuning(
        /** So lange (s) nach dem Erkennen des Lifts: Dann steht das Ende der Abfahrt fest. */
        val delay: Double = 20.0,
        /** So oft nachsehen, bis die Erkennung den Lift bestätigt (in den Replays rund 75 s nach dem Einsteigen). */
        val tries: Int = 6,
        /** Kürzere Rutscher (Höhenmeter) sind keine Ansage wert. */
        val minDescent: Double = 30.0,
        /** So viel schneller (m/s) als alle Abfahrten davor heißt „deine schnellste heute“. */
        val fasterBy: Double = 0.3,
    )

    companion object {
        /** Die letzte Abfahrt, wenn man danach in einen Lift gestiegen ist. */
        fun latest(segments: List<Segment>, tuning: Tuning = Tuning()): RunAnnouncement? {
            val ride = segments.lastOrNull() ?: return null
            if (ride.kind != SegmentKind.LIFT || ride.isDownhillRide) return null
            val runs = segments.filter { it.kind == SegmentKind.RUN }
            // Nur, was seit dem vorigen Lift gefahren wurde: Beim Umsteigen von Lift zu Lift gibt es nichts zu sagen.
            val before = segments.dropLast(1).lastOrNull { it.kind == SegmentKind.LIFT }?.end ?: Double.NEGATIVE_INFINITY
            val run = runs.lastOrNull() ?: return null
            if (run.end <= before || run.descent < tuning.minDescent) return null
            return RunAnnouncement(run.start, text(runs, tuning))
        }

        /** Die letzte fertige Abfahrt, wenn jemand danach fragt. Wer gerade fährt, meint die davor (iOS 4.38). */
        fun lastFinished(segments: List<Segment>, tuning: Tuning = Tuning()): String? {
            val done = if (segments.lastOrNull()?.kind == SegmentKind.RUN) segments.dropLast(1) else segments
            val runs = done.filter { it.kind == SegmentKind.RUN }
            return if (runs.isEmpty()) null else text(runs, tuning)
        }

        /** Text zur letzten dieser Abfahrten. */
        private fun text(runs: List<Segment>, tuning: Tuning): String {
            val run = runs.last()
            var text = "Abfahrt ${runs.size}: ${distance(run.distance)}, ${(run.descent / 10).roundToInt() * 10} Höhenmeter, " +
                "Spitze ${(run.maxSpeed * 3.6).roundToInt()} Kilometer pro Stunde."
            if (isFastest(runs, tuning)) text += " Deine schnellste heute."
            return text
        }

        /** Ob die letzte dieser Abfahrten schneller war als alle davor (bei der ersten nie). */
        fun isFastest(runs: List<Segment>, tuning: Tuning = Tuning()): Boolean {
            val last = runs.lastOrNull() ?: return false
            val before = runs.dropLast(1).maxOfOrNull { it.maxSpeed } ?: return false
            return last.maxSpeed > before + tuning.fasterBy
        }

        private fun distance(meters: Double): String {
            if (meters < 950) return "${(meters / 50).roundToInt() * 50} Meter"
            val tenths = (meters / 100).roundToInt()
            val km = if (tenths % 10 == 0) "${tenths / 10}" else "${tenths / 10},${tenths % 10}"
            return if (km == "1") "ein Kilometer" else "$km Kilometer"
        }
    }
}
