package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.LiftKind
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.geo.Planar
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Erkennt Talfahrten mit einer Kabinenbahn (wie `DownhillRides.swift`, z. B. abends mit der Silvrettabahn ins Tal).
 * Tempo und Sinkrate sehen aus wie eine Abfahrt, deshalb entscheidet die Trasse: Wer ihr am Stück von oben nach unten
 * folgt, sitzt in der Bahn. Sessel- und Schlepplifte bleiben außen vor (Ausnahmen mit „Tag korrigieren“).
 */
class DownhillRides(lifts: List<Lift>, val tuning: Tuning = Tuning.standard) {
    data class Tuning(
        /** So nah muss man an der Trasse sein, m (GPS ist in der Kabine ungenau). */
        val maxOffset: Double = 40.0,
        /** So viel einer Sektion muss man ihr am Stück folgen. In Ischgl liegt keine Piste auf mehr als 27 % einer
         *  Trasse am Stück näher als 35 m. */
        val minCoverage: Double = 0.7,
        /** So weit darf der Weg entlang der Trasse zurückspringen (GPS-Zittern), m. */
        val maxBacktrack: Double = 60.0,
        /** Schneller fährt keine Bahn im Mittel, m/s. */
        val maxAverageSpeed: Double = 13.0,
        val minPoints: Int = 4,
        /** Einzelne Ausreißer neben der Trasse: höchstens so lange am Stück (s) und insgesamt so wenige Punkte. */
        val maxOutlierTime: Double = 15.0,
        val maxOutlierShare: Double = 0.1,
        /** Sektionen einer Bahn mit so kurzer Pause dazwischen (Umlauf in der Mittelstation) sind eine Fahrt, s. */
        val maxSectionGap: Double = 180.0,
    ) {
        companion object { val standard = Tuning() }
    }

    private class Section(val key: String, val projection: LocalProjection, val line: List<Planar>, val along: List<Double>) {
        val length: Double get() = along.last()
    }

    private val sections: List<Section> = lifts.mapNotNull { lift ->
        if (lift.kind !in setOf(LiftKind.CABLE_CAR, LiftKind.GONDOLA, LiftKind.MIXED_LIFT) || lift.line.size < 2) return@mapNotNull null
        val projection = LocalProjection(lift.line.first())
        val line = lift.line.map { projection.project(it) }
        val along = ArrayList<Double>(line.size).apply { add(0.0) }
        for (i in 1 until line.size) along += along.last() + hypot(line[i].east - line[i - 1].east, line[i].north - line[i - 1].north)
        if (along.last() <= 200) null else Section(lift.groupKey, projection, line, along)
    }

    /** Ersetzt in den Abfahrten jede Talfahrt durch eine Liftfahrt; der Rest der Abfahrt bleibt. */
    fun apply(segments: List<Segment>, points: List<TrackPoint>, segmentTuning: SegmentTuning): List<Segment> {
        if (sections.isEmpty()) return segments
        val out = mutableListOf<Segment>()
        for (s in segments) {
            if (s.kind != SegmentKind.RUN || s.endIndex >= points.size) { out += s; continue }
            val rides = rides(points, s.startIndex..s.endIndex)
            if (rides.isEmpty()) { out += s; continue }
            var next = s.startIndex
            for (r in rides) {
                if (r.first > next) out += rest(points, next, r.first - 1, segmentTuning)
                out += SegmentDetector.makeSegment(SegmentKind.LIFT, points, r.first, r.last, segmentTuning)
                next = r.last + 1
            }
            if (next <= s.endIndex) out += rest(points, next, s.endIndex, segmentTuning)
        }
        val unchanged = out.size == segments.size && out.zip(segments).all { (a, b) -> a.kind == b.kind }
        return if (unchanged) segments else joined(out, points, segmentTuning)
    }

    /** Zeiträume (Punkt-Indizes), in denen man mit einer Kabinenbahn hinunterfuhr. */
    fun rides(points: List<TrackPoint>, range: IntRange): List<IntRange> {
        val found = mutableListOf<Pair<String, IntRange>>()
        for (section in sections) {
            for (r in rides(section, points, range)) {
                if (found.none { (_, f) -> f.first <= r.last && r.first <= f.last }) found += section.key to r
            }
        }
        found.sortBy { it.second.first }
        // Sektionen derselben Bahn verbinden
        val out = mutableListOf<Pair<String, IntRange>>()
        for (f in found) {
            val last = out.lastOrNull()
            if (last != null && last.first == f.first &&
                points[f.second.first].timestamp - points[last.second.last].timestamp <= tuning.maxSectionGap
            ) {
                out[out.size - 1] = last.first to (last.second.first..f.second.last)
            } else {
                out += f
            }
        }
        return out.map { it.second }
    }

    private fun rides(section: Section, points: List<TrackPoint>, range: IntRange): List<IntRange> {
        val out = mutableListOf<IntRange>()
        var start: Int? = null
        var last = range.first   // letzter Punkt an der Trasse
        var outliers = 0
        var highest = 0.0
        var lowest = 0.0
        fun begin(i: Int, along: Double) { start = i; last = i; outliers = 0; highest = along; lowest = along }
        fun close() {
            val a = start
            start = null
            if (a == null || last - a + 1 < tuning.minPoints || highest - lowest < tuning.minCoverage * section.length) return
            if (outliers > tuning.maxOutlierShare * (last - a + 1) || points[last].altitude >= points[a].altitude) return
            val duration = points[last].timestamp - points[a].timestamp
            if (duration <= 0 || (highest - lowest) / duration > tuning.maxAverageSpeed) return
            out += a..last
        }
        for (i in range) {
            val p = position(points[i].coordinate, section)
            if (p == null || p.first > tuning.maxOffset) {
                if (start == null) continue
                if (points[i].timestamp - points[last].timestamp <= tuning.maxOutlierTime) outliers += 1 else close()
                continue
            }
            val along = p.second
            when {
                start == null -> begin(i, along)
                along > lowest + tuning.maxBacktrack -> { close(); begin(i, along) }   // es geht wieder bergauf
                highest - along < 15 && points[i].speed < 1 -> begin(i, along)   // Warten an der Bergstation gehört nicht zur Fahrt
                else -> { last = i; lowest = min(lowest, along); highest = max(highest, along) }
            }
        }
        close()
        return out
    }

    /** Abstand zur Trasse und Strecke ab der Talstation, m. */
    private fun position(c: GeoPoint, s: Section): Pair<Double, Double>? {
        val q = s.projection.project(c)
        var best: Pair<Double, Double>? = null
        for (i in 1 until s.line.size) {
            val a = s.line[i - 1]
            val b = s.line[i]
            val dx = b.east - a.east
            val dy = b.north - a.north
            val length2 = dx * dx + dy * dy
            if (length2 <= 0) continue
            val t = max(0.0, min(1.0, ((q.east - a.east) * dx + (q.north - a.north) * dy) / length2))
            val offset = hypot(a.east + t * dx - q.east, a.north + t * dy - q.north)
            if (offset < (best?.first ?: Double.POSITIVE_INFINITY)) best = offset to (s.along[i - 1] + t * sqrt(length2))
        }
        return best
    }

    /** Was von der Abfahrt übrig bleibt: der Weg zur Bahn oder von ihr weg, meist mit etwas Warten. */
    private fun rest(p: List<TrackPoint>, a: Int, b: Int, tuning: SegmentTuning): List<Segment> {
        var end = b
        while (end > a && p[end].speed < tuning.stationarySpeed) end -= 1
        if (end < b && p[b].timestamp - p[end].timestamp >= tuning.minSegmentDuration) {
            return listOf(ski(p, a, end, tuning), SegmentDetector.makeSegment(SegmentKind.QUEUE, p, end + 1, b, tuning))
        }
        return listOf(ski(p, a, b, tuning))
    }

    private fun ski(p: List<TrackPoint>, a: Int, b: Int, tuning: SegmentTuning): Segment {
        val s = SegmentDetector.makeSegment(SegmentKind.RUN, p, a, b, tuning)
        if (s.descent < tuning.minRunDescent || s.maxSpeed < tuning.minRunMaxSpeed) {
            return s.copy(kind = if (s.maxSpeed < tuning.stationarySpeed) SegmentKind.PAUSE else SegmentKind.WALK)
        }
        return s
    }

    /** Gleiche Arten hintereinander zusammenfassen. Zwei Liftfahrten bleiben zwei. */
    private fun joined(segments: List<Segment>, p: List<TrackPoint>, tuning: SegmentTuning): List<Segment> {
        val out = mutableListOf<Segment>()
        for (s in segments) {
            val last = out.lastOrNull()
            if (last != null && last.kind == s.kind && s.kind != SegmentKind.LIFT) {
                out[out.size - 1] = SegmentDetector.makeSegment(s.kind, p, last.startIndex, s.endIndex, tuning)
            } else {
                out += s
            }
        }
        return out
    }
}

/** Mit der Bahn ins Tal statt auf den Berg. */
val Segment.isDownhillRide: Boolean get() = kind == SegmentKind.LIFT && descent > ascent

/** „↑ 640 m“ bzw. bei Talfahrten „↓ 640 m“: die Höhenmeter, um die es bei der Fahrt ging. */
val Segment.rideElevation: Double get() = if (isDownhillRide) descent else ascent
