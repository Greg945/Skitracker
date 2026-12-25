package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.SegmentKind

/** Was sich an Abfahrten und Liftfahrten zwischen zwei Auswertungen desselben Tages ändert (wie `SegmentComparison.swift`). */
object SegmentComparison {
    data class Change(/** false = fällt weg. */ val isAdded: Boolean, val segment: Segment)

    /**
     * Nach Uhrzeit. Eine Fahrt gilt als dieselbe, wenn sie sich mit einer der gleichen Art mindestens zur Hälfte der längeren deckt.
     * Zerfällt eine Abfahrt in zwei gleich lange, sind das deshalb eine weniger und zwei mehr.
     */
    fun changes(old: List<Segment>, new: List<Segment>, minOverlap: Double = 0.5): List<Change> {
        fun rides(list: List<Segment>) = list.filter { it.kind == SegmentKind.RUN || it.kind == SegmentKind.LIFT }
        fun Segment.isIn(list: List<Segment>) = list.any { o ->
            o.kind == kind && minOf(o.end, end) - maxOf(o.start, start) > minOverlap * maxOf(o.duration, duration)
        }
        val a = rides(old)
        val b = rides(new)
        return (a.filter { !it.isIn(b) }.map { Change(false, it) } + b.filter { !it.isIn(a) }.map { Change(true, it) }).sortedBy { it.segment.start }
    }
}
