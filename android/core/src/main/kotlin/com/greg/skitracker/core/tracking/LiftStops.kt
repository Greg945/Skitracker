package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Lift
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.geo.LocalProjection
import com.greg.skitracker.core.geo.Planar
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Trasse eines Lifts von der Tal- zur Bergstation, in Metern (wie `LiftLine` in `LiftStops.swift`). */
class LiftLine private constructor(val key: String, private val projection: LocalProjection, private val line: List<Planar>, private val along: List<Double>) {
    val length: Double get() = along.last()

    /** Abstand zur Trasse und Strecke ab der Talstation, m. */
    fun position(c: GeoPoint): Pair<Double, Double>? {
        val q = projection.project(c)
        var best: Pair<Double, Double>? = null
        for (i in 1 until line.size) {
            val a = line[i - 1]
            val b = line[i]
            val dx = b.east - a.east
            val dy = b.north - a.north
            val length2 = dx * dx + dy * dy
            if (length2 <= 0) continue
            val t = max(0.0, min(1.0, ((q.east - a.east) * dx + (q.north - a.north) * dy) / length2))
            val offset = hypot(a.east + t * dx - q.east, a.north + t * dy - q.north)
            if (offset < (best?.first ?: Double.POSITIVE_INFINITY)) best = offset to (along[i - 1] + t * sqrt(length2))
        }
        return best
    }

    companion object {
        fun of(lift: Lift, minLength: Double = 200.0): LiftLine? {
            if (lift.line.size < 2) return null
            val projection = LocalProjection(lift.line.first())
            val line = lift.line.map { projection.project(it) }
            val along = ArrayList<Double>(line.size).apply { add(0.0) }
            for (i in 1 until line.size) along += along.last() + hypot(line[i].east - line[i - 1].east, line[i].north - line[i - 1].north)
            return if (along.last() <= minLength) null else LiftLine(lift.groupKey, projection, line, along)
        }
    }
}

/**
 * Fügt Liftfahrten zusammen, bei denen der Lift unterwegs stehen blieb oder die Höhe bei schlechtem Empfang kurz nicht stieg
 * (wie `LiftStops.swift`). Aus Tempo und Höhe allein sieht das aus wie zwei Liftfahrten mit Anstehen oder Gehen dazwischen. Entscheidend ist der Ort: Mitten auf der Trasse steigt niemand um.
 */
class LiftStops(lifts: List<Lift>, val tuning: Tuning = Tuning.standard) {
    data class Tuning(
        /** So nah muss man an der Trasse sein, m. */
        val maxOffset: Double = 40.0,
        /** Näher an einer Station kann es ein echter Umstieg sein, m. */
        val stationMargin: Double = 80.0,
        /** So weit vor und nach dem Halt muss man derselben Trasse bergauf folgen, m. */
        val minProgress: Double = 60.0,
        /** Dasselbe, wenn der Lift dazwischen nicht stand, m. */
        val minMovingProgress: Double = 30.0,
        /** Langsamer als das ist es ohne Halt wirklich Gehen, m/s. */
        val minMovingSpeed: Double = 1.8,
        /** Bei ungenaueren Orten (m) darf man um den Unterschied weiter weg sein, höchstens um den zweiten Wert, m. */
        val goodAccuracy: Double = 15.0,
        val maxExtraOffset: Double = 30.0,
        /** Gehen oder Sonstiges ist eine Liftfahrt, wenn es diesem Anteil einer Trasse bergauf folgt, im Mittel höchstens so schnell, m/s. */
        val minRideShare: Double = 0.5,
        val maxMeanSpeed: Double = 13.0,
        /** So viele Punkte einer vermeintlichen Abfahrt oder Liftfahrt müssen an der Trasse liegen. */
        val minRunShare: Double = 0.8,
        /** So weit streut das GPS im Stand, m. */
        val maxDrift: Double = 60.0,
        /** Länger steht kein Lift, ohne dass geräumt wird, s. */
        val maxStop: Double = 90 * 60.0,
    ) {
        companion object { val standard = Tuning() }
    }

    private val lines = lifts.mapNotNull { LiftLine.of(it) }

    fun apply(segments: List<Segment>, points: List<TrackPoint>, segmentTuning: SegmentTuning): List<Segment> {
        val segs = segments.map { s ->
            if (isUnseenRide(s, points, segmentTuning)) SegmentDetector.makeSegment(SegmentKind.LIFT, points, s.startIndex, s.endIndex, segmentTuning) else s
        }.toMutableList()
        var i = 0
        while (i < segs.size) {
            val next = if (canRide(segs[i].kind) || segs[i].kind == SegmentKind.RUN) continuation(i, segs, points) else null
            if (next == null) { i += 1; continue }
            val merged = SegmentDetector.makeSegment(SegmentKind.LIFT, points, segs[i].startIndex, segs[next].endIndex, segmentTuning)
            for (k in next downTo i) segs.removeAt(k)
            segs.add(i, merged)
            // Ein Lift kann mehrmals stehen: denselben Abschnitt noch einmal prüfen.
        }
        return segs
    }

    /** Kurze Stücke vor oder nach dem Halt hält die Erkennung für Gehen, weil sie zu wenig steigen. */
    private fun canRide(kind: SegmentKind) = kind == SegmentKind.LIFT || kind == SegmentKind.WALK

    /** Abschnitt, in dem die Fahrt nach einem Halt weitergeht. */
    private fun continuation(i: Int, segs: List<Segment>, points: List<TrackPoint>): Int? {
        var j = i + 1
        while (j < segs.size && (segs[j].kind == SegmentKind.PAUSE || segs[j].kind == SegmentKind.QUEUE)) j += 1
        if (j == i + 1) return if (continuesMoving(segs, i, points)) j else null
        if (j >= segs.size || !canRide(segs[i].kind) || !canRide(segs[j].kind)) return null
        if (segs[i].kind != SegmentKind.LIFT && segs[j].kind != SegmentKind.LIFT) return null
        if (segs[j].endIndex >= points.size || segs[j].start - segs[i].end > tuning.maxStop) return null
        val stop = segs[i + 1].startIndex..segs[j - 1].endIndex
        val at = points[stop.first]
        if (stop.any { GeoMath.distance(points[it].coordinate, at.coordinate) > tuning.maxDrift }) return null
        val rides = lines.any { line ->
            val s = position(at, line) ?: return@any false
            if (s < tuning.stationMargin || s > line.length - tuning.stationMargin) return@any false
            follows(segs[i], points, line) { it <= s - tuning.minProgress } && follows(segs[j], points, line) { it >= s + tuning.minProgress }
        }
        return if (rides) j else null
    }

    /** Zwei Stücke direkt hintereinander, die derselben Trasse bergauf folgen, das zweite dort, wo das erste aufhört. */
    private fun continuesMoving(segs: List<Segment>, i: Int, points: List<TrackPoint>): Boolean {
        val a = segs[i]
        val b = segs.getOrNull(i + 1) ?: return false
        // Auch eine „Abfahrt“ zählt: Die Trasse entlang nach oben fährt niemand Ski, da täuscht die Höhe (Gondel über einer Senke).
        if (!canRide(b.kind) && b.kind != SegmentKind.RUN) return false
        if (a.kind != SegmentKind.LIFT && b.kind != SegmentKind.LIFT || b.endIndex >= points.size) return false
        if (listOf(a, b).any { it.kind != SegmentKind.LIFT && it.averageSpeed < tuning.minMovingSpeed }) return false
        val at = points[b.startIndex]
        return lines.any { line ->
            val s = position(at, line) ?: return@any false
            if (s < tuning.stationMargin || s > line.length - tuning.stationMargin) return@any false
            follows(a, points, line) { it <= s - tuning.minMovingProgress } && follows(b, points, line) { it >= s + tuning.minMovingProgress }
        }
    }

    /** Ob der Abschnitt an der Trasse liegt und die verlangte Stelle erreicht. Gehen muss ganz an der Trasse liegen. */
    private fun follows(s: Segment, points: List<TrackPoint>, line: LiftLine, reaches: (Double) -> Boolean): Boolean {
        val positions = (s.startIndex..s.endIndex).map { position(points[it], line) }
        if (positions.none { it != null && reaches(it) }) return false
        if (s.kind == SegmentKind.RUN) {
            // Eine echte Abfahrt führt nur ein Stück an der Trasse entlang, und dann nach unten.
            val along = positions.filterNotNull()
            return along.size >= tuning.minRunShare * positions.size && along.last() - along.first() >= tuning.minMovingProgress
        }
        return s.kind == SegmentKind.LIFT || positions.all { it != null }
    }

    /** Gehen oder Sonstiges, das einem Lift über einen großen Teil der Trasse bergauf folgt, zügig und ohne Ausreißer im Mittel. */
    private fun isUnseenRide(s: Segment, points: List<TrackPoint>, segmentTuning: SegmentTuning): Boolean {
        if (s.kind != SegmentKind.WALK && s.kind != SegmentKind.OTHER || s.endIndex >= points.size) return false
        if (s.duration < segmentTuning.minLiftDuration || s.ascent < segmentTuning.minLiftAscent) return false
        if (s.averageSpeed !in tuning.minMovingSpeed..tuning.maxMeanSpeed) return false
        return lines.any { line ->
            val positions = (s.startIndex..s.endIndex).map { position(points[it], line) }
            val along = positions.filterNotNull()
            along.isNotEmpty() && along.size >= tuning.minRunShare * positions.size &&
                along.last() - along.first() >= tuning.minRideShare * line.length
        }
    }

    private fun position(p: TrackPoint, line: LiftLine): Double? {
        val limit = tuning.maxOffset + min(max(0.0, p.horizontalAccuracy - tuning.goodAccuracy), tuning.maxExtraOffset)
        return line.position(p.coordinate)?.takeIf { it.first <= limit }?.second
    }
}
