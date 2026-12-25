package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.sensors.MotionTuning
import com.greg.skitracker.core.tracking.Segment
import com.greg.skitracker.core.tracking.TrackPoint

/** Alle Sprünge eines Skitags der Reihe nach, mit der Abfahrt, in der sie waren. */
data class DayJumps(val entries: List<Entry> = emptyList()) {
    /** [run]: Abfahrt, ab 0. */
    data class Entry(val run: Int, val jump: MotionTechnique.Jump)

    val isEmpty: Boolean get() = entries.isEmpty()
    val totalAirtime: Double get() = entries.sumOf { it.jump.airtime }

    /** Die längsten zuerst; bei gleicher Flugzeit der frühere. */
    fun longest(count: Int): List<Entry> =
        entries.sortedWith(compareByDescending<Entry> { it.jump.airtime }.thenBy { it.jump.index }).take(count)

    companion object {
        /** Dieselbe Rechnung wie auf der Seite der Abfahrt, damit beide dasselbe zeigen. */
        fun of(runs: List<Segment>, points: List<TrackPoint>, tuning: MotionTuning = MotionTuning.standard): DayJumps {
            val out = ArrayList<Entry>()
            runs.forEachIndexed { i, run ->
                for (jump in MotionTechnique.analyze(run, points, tuning)?.jumps.orEmpty())
                    if (out.lastOrNull()?.jump?.index != jump.index) out += Entry(i, jump)
            }
            return DayJumps(out)
        }
    }
}
