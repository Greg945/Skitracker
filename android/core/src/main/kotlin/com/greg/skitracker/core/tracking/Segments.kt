package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.geo.GeoMath
import com.greg.skitracker.core.matching.ElementMatch
import com.greg.skitracker.core.matching.MapMatcher
import kotlinx.serialization.Serializable
import kotlin.math.max
import kotlin.math.min

/** Ein Abschnitt des Skitags (Abfahrt, Liftfahrt, Pause, …) mit eigener Statistik. */
@Serializable
data class Segment(
    val kind: SegmentKind,
    val start: Time,
    val end: Time,
    /** Index des ersten und letzten Punkts (inklusive). */
    val startIndex: Int,
    val endIndex: Int,
    /** Strecke in m. */
    val distance: Double = 0.0,
    val ascent: Double = 0.0,
    val descent: Double = 0.0,
    /** Höchstgeschwindigkeit in m/s (über 3 Punkte gehalten). */
    val maxSpeed: Double = 0.0,
    val startAltitude: Double = 0.0,
    val endAltitude: Double = 0.0,
    /** Pisten bzw. Lift in zeitlicher Reihenfolge; null ohne Skigebietsdaten. */
    val matches: List<ElementMatch>? = null,
) {
    /** Hauptpiste bzw. Lift: der längste zugeordnete Teil. */
    val primaryKey: String? get() = matches?.filter { it.key != null }?.maxByOrNull { it.distance }?.key
    val duration: Double get() = end - start
    val averageSpeed: Double get() = if (duration > 0) distance / duration else 0.0
    val pointCount: Int get() = endIndex - startIndex + 1
}

/** Kennzahlen eines Tages, abgeleitet aus seinen Abschnitten. */
class DaySummary(segments: List<Segment>) {
    val runs = mutableListOf<Segment>()
    val lifts = mutableListOf<Segment>()
    private val timeByKind = mutableMapOf<SegmentKind, Double>()
    var runDistance = 0.0
        private set

    init {
        for (s in segments) {
            timeByKind[s.kind] = (timeByKind[s.kind] ?: 0.0) + s.duration
            when (s.kind) {
                SegmentKind.RUN -> { runs.add(s); runDistance += s.distance }
                SegmentKind.LIFT -> lifts.add(s)
                else -> Unit
            }
        }
    }

    fun time(kind: SegmentKind): Double = timeByKind[kind] ?: 0.0

    /** Wie oft jede Piste gefahren wurde (eine Abfahrt zählt je Piste höchstens einmal). */
    val pisteCounts: Map<String, Int>
        get() {
            val counts = mutableMapOf<String, Int>()
            for (run in runs) for (key in (run.matches ?: emptyList()).mapNotNull { it.key }.toSet()) {
                counts[key] = (counts[key] ?: 0) + 1
            }
            return counts
        }

    /** Wie oft jeder Lift genommen wurde. */
    val liftCounts: Map<String, Int>
        get() {
            val counts = mutableMapOf<String, Int>()
            for (lift in lifts) lift.primaryKey?.let { counts[it] = (counts[it] ?: 0) + 1 }
            return counts
        }

    val longestRun: Segment? get() = runs.maxByOrNull { it.distance }
    val fastestRun: Segment? get() = runs.maxByOrNull { it.maxSpeed }

    companion object {
        /** Wartezeit (Anstehen) direkt vor einer Liftfahrt. */
        fun waitBefore(lift: Segment, segments: List<Segment>): Double? {
            val i = segments.indexOf(lift)
            if (i <= 0 || segments[i - 1].kind != SegmentKind.QUEUE) return null
            return segments[i - 1].duration
        }
    }
}

/** Einstellungen der Abschnitts-Erkennung. Werte wie iOS (`SegmentTuning`). */
@Serializable
data class SegmentTuning(
    val verticalWindow: Double = 10.0,
    val stationarySpeed: Double = 1.0,
    val liftClimbRate: Double = 0.3,
    val runSinkRate: Double = 0.3,
    val flatRunSpeed: Double = 3.0,
    val minSegmentDuration: Double = 15.0,
    val maxRunInterruption: Double = 120.0,
    val minLiftAscent: Double = 50.0,
    val minLiftDuration: Double = 60.0,
    /** Schneller (m/s, über 3 Punkte gehalten) fährt keine Bahn: Dann war es ein Auto oder der Skibus. */
    val maxLiftSpeed: Double = 15.0,
    val minRunDescent: Double = 30.0,
    val minRunMaxSpeed: Double = 4.0,
    val maxQueueDuration: Double = 20 * 60.0,
    /** Eine Schlange rückt in Schritten vor: So weit weg vom Einstieg gehört Stehen und Aufrücken noch dazu, m, */
    val queueRadius: Double = 120.0,
    /** so lange steht sie dabei höchstens am Stück, s (länger ist es die Hütte daneben), und so weit rückt sie höchstens auf, m. */
    val maxQueueStop: Double = 4 * 60.0,
    val maxQueueStep: Double = 60.0,
    val altitudeHysteresis: Double = 2.0,
    val maxGapForDistance: Double = 120.0,
) {
    companion object {
        val standard = SegmentTuning()
    }
}

/**
 * Teilt die Punkte eines Tages in Abfahrten, Liftfahrten, Pausen, Anstehen und Gehen.
 * Rein und deterministisch. Gegenstück zu `Core/Tracking/SegmentDetector.swift`.
 */
object SegmentDetector {
    /** Bei Änderungen am Verfahren erhöhen (wie iOS). 3: Autofahrt bergauf ist keine Liftfahrt.
     *  4: Eine Schlange, die in Schritten vorrückt, ist ein einziges Anstehen. */
    const val VERSION = 4

    fun detect(points: List<TrackPoint>, tuning: SegmentTuning = SegmentTuning.standard): List<Segment> {
        if (points.size < 2) return emptyList()
        val labels = rawLabels(points, tuning)

        var segs = mutableListOf<Segment>()
        var start = 0
        for (i in 1..points.size) {
            if (i == points.size || labels[i] != labels[start]) {
                segs.add(makeSegment(labels[start], points, start, i - 1, tuning))
                start = i
            }
        }

        segs = absorbTiny(segs, points, tuning)
        segs = relabelImplausible(segs, tuning)
        segs = merge(segs, points, tuning)
        segs = bridgeRunInterruptions(segs, points, tuning)
        segs = relabelImplausible(segs, tuning)
        segs = merge(segs, points, tuning)
        for (i in 0 until segs.size - 1) {
            if (segs[i].kind == SegmentKind.PAUSE && segs[i + 1].kind == SegmentKind.LIFT &&
                segs[i].duration <= tuning.maxQueueDuration
            ) {
                segs[i] = segs[i].copy(kind = SegmentKind.QUEUE)
            }
        }
        return joinMovingQueues(segs, points, tuning)
    }

    /** Stehen, ein Stück aufrücken, wieder stehen: Vor einem Lift ist das zusammen ein Anstehen. Beginnt immer mit Stehen, der Weg zur Schlange
     *  gehört nicht dazu. */
    private fun joinMovingQueues(segs: MutableList<Segment>, p: List<TrackPoint>, tuning: SegmentTuning): List<Segment> {
        var i = segs.size - 1
        while (i > 0) {
            if (segs[i].kind == SegmentKind.LIFT) {
                val boarding = p[segs[i].startIndex]
                var first: Int? = null
                var k = i - 1
                while (k >= 0 && boarding.timestamp - segs[k].start <= tuning.maxQueueDuration) {
                    val s = segs[k]
                    val fits = when (s.kind) {
                        SegmentKind.QUEUE -> true
                        SegmentKind.PAUSE -> s.duration <= tuning.maxQueueStop
                        SegmentKind.WALK -> s.distance <= tuning.maxQueueStep
                        else -> false
                    }
                    if (!fits || s.kind != SegmentKind.QUEUE &&
                        (s.startIndex..s.endIndex).any { GeoMath.distance(p[it].coordinate, boarding.coordinate) > tuning.queueRadius }) break
                    if (s.kind != SegmentKind.WALK) first = k
                    k--
                }
                if (first != null && first < i - 1) {
                    val queue = makeSegment(SegmentKind.QUEUE, p, segs[first].startIndex, segs[i - 1].endIndex, tuning)
                    segs.subList(first, i).clear()
                    segs.add(first, queue)
                    i = first
                }
            }
            i--
        }
        return segs
    }

    private fun rawLabels(p: List<TrackPoint>, tuning: SegmentTuning): Array<SegmentKind> {
        val labels = Array(p.size) { SegmentKind.OTHER }
        var lo = 0
        var hi = 0
        for (i in p.indices) {
            val t = p[i].timestamp
            while (p[lo].timestamp < t - tuning.verticalWindow) lo += 1
            while (hi + 1 < p.size && p[hi + 1].timestamp <= t + tuning.verticalWindow) hi += 1
            val a = min(lo, max(i - 1, 0))
            val b = max(hi, min(i + 1, p.size - 1))
            val dt = p[b].timestamp - p[a].timestamp
            val vz = if (dt > 0) (p[b].altitude - p[a].altitude) / dt else 0.0
            val v = p[i].speed
            labels[i] = when {
                vz > tuning.liftClimbRate && v >= tuning.stationarySpeed -> SegmentKind.LIFT
                v < tuning.stationarySpeed -> SegmentKind.PAUSE
                vz < -tuning.runSinkRate || v >= tuning.flatRunSpeed -> SegmentKind.RUN
                else -> SegmentKind.WALK
            }
        }
        return labels
    }

    private fun absorbTiny(input: List<Segment>, p: List<TrackPoint>, tuning: SegmentTuning): MutableList<Segment> {
        // Bis zum Schluss nur mit Art und Grenzen (wie iOS 4.25): An einem langen Tag gibt es Hunderte davon, und die Statistik
        // nach jedem neu zu rechnen, dauerte mit jeder Stunde länger. Die kürzesten zuerst.
        class Part(val kind: SegmentKind, var first: Int, var last: Int, val original: Int?)
        val parts = input.indices.mapTo(ArrayList()) { Part(input[it].kind, input[it].startIndex, input[it].endIndex, it) }
        fun duration(s: Part) = p[s.last].timestamp - p[s.first].timestamp
        fun shortest(): Int? {
            var best: Int? = null
            var length = tuning.minSegmentDuration
            for (i in parts.indices) {
                val span = if (i + 1 < parts.size) p[parts[i + 1].first].timestamp - p[parts[i].first].timestamp else duration(parts[i])
                if (span < length) { best = i; length = span }
            }
            return best
        }
        while (parts.size > 1) {
            val i = shortest() ?: break
            val prev = if (i > 0) parts[i - 1] else null
            val next = if (i + 1 < parts.size) parts[i + 1] else null
            val kind = if (prev != null && next != null) {
                if (prev.kind == next.kind || duration(prev) >= duration(next)) prev.kind else next.kind
            } else {
                (prev ?: next)!!.kind
            }
            // Mit jedem Nachbarn gleicher Art verschmelzen
            val joined = Part(kind, parts[i].first, parts[i].last, null)
            var lo = i
            var hi = i
            if (next != null && next.kind == kind) { joined.last = next.last; hi = i + 1 }
            if (prev != null && prev.kind == kind) { joined.first = prev.first; lo = i - 1 }
            for (k in hi downTo lo) parts.removeAt(k)
            parts.add(lo, joined)
        }
        return parts.mapTo(ArrayList()) { part -> part.original?.let { input[it] } ?: makeSegment(part.kind, p, part.first, part.last, tuning) }
    }

    private fun bridgeRunInterruptions(
        input: List<Segment>, p: List<TrackPoint>, tuning: SegmentTuning,
    ): MutableList<Segment> {
        var segs = input.toMutableList()
        var i = 1
        while (i + 1 < segs.size) {
            val next = (i until segs.size).firstOrNull { segs[it].kind == SegmentKind.RUN }
            val ok = segs[i - 1].kind == SegmentKind.RUN && segs[i].kind != SegmentKind.RUN && next != null &&
                segs[next].start - segs[i].start <= tuning.maxRunInterruption &&
                (i until next).all { segs[it].kind != SegmentKind.LIFT || segs[it].ascent < tuning.minLiftAscent }
            if (!ok) {
                i += 1
                continue
            }
            for (k in i until next!!) segs[k] = segs[k].copy(kind = SegmentKind.RUN)
            segs = merge(segs, p, tuning)
            i = max(1, i - 1)
        }
        return segs
    }

    private fun relabelImplausible(input: List<Segment>, tuning: SegmentTuning): MutableList<Segment> =
        input.map { s ->
            when {
                s.kind == SegmentKind.LIFT && s.maxSpeed > tuning.maxLiftSpeed -> s.copy(kind = SegmentKind.OTHER)
                s.kind == SegmentKind.LIFT && (s.ascent < tuning.minLiftAscent || s.duration < tuning.minLiftDuration) ->
                    s.copy(kind = SegmentKind.WALK)
                s.kind == SegmentKind.RUN && (s.descent < tuning.minRunDescent || s.maxSpeed < tuning.minRunMaxSpeed) ->
                    s.copy(kind = if (s.maxSpeed < tuning.stationarySpeed) SegmentKind.PAUSE else SegmentKind.WALK)
                else -> s
            }
        }.toMutableList()

    private fun merge(segs: List<Segment>, p: List<TrackPoint>, tuning: SegmentTuning): MutableList<Segment> {
        val out = mutableListOf<Segment>()
        for (s in segs) {
            val last = out.lastOrNull()
            if (last != null && last.kind == s.kind) {
                out[out.size - 1] = makeSegment(s.kind, p, last.startIndex, s.endIndex, tuning)
            } else {
                out.add(s)
            }
        }
        return out
    }

    fun makeSegment(kind: SegmentKind, p: List<TrackPoint>, a: Int, b: Int, tuning: SegmentTuning): Segment {
        var distance = 0.0
        var maxSpeed = 0.0
        val elevation = ElevationCounter()
        val window = ArrayList<Double>(4)
        val check = DistanceCheck()
        for (i in a..b) {
            elevation.add(p[i].altitude, tuning.altitudeHysteresis)
            window.add(p[i].speed)
            if (window.size > 3) window.removeAt(0)
            if (window.size == 3) maxSpeed = max(maxSpeed, window.min())
            if (i == a) {
                check.add(p[i].timestamp, p[i].coordinate, p[i].horizontalAccuracy, 0.0)
                continue
            }
            val dt = p[i].timestamp - p[i - 1].timestamp
            val v0 = p[i - 1].speed
            val v1 = p[i].speed
            if (dt > GapDistance.SHORT_STEP) check.reset()
            val step = if (dt <= 0 || (v1 < tuning.stationarySpeed && v0 < tuning.stationarySpeed)) 0.0 else if (dt <= GapDistance.SHORT_STEP) (v0 + v1) / 2 * dt else {
                val straight = GeoMath.distance(p[i - 1].coordinate, p[i].coordinate)
                if (dt <= tuning.maxGapForDistance) GapDistance.limited((v0 + v1) / 2 * dt, straight, dt) else GapDistance.afterLongGap(straight, dt)
            }
            distance += step + check.add(p[i].timestamp, p[i].coordinate, p[i].horizontalAccuracy, step)
        }
        if (b - a + 1 < 3) maxSpeed = (a..b).minOfOrNull { p[it].speed } ?: 0.0
        return Segment(
            kind = kind, start = p[a].timestamp, end = p[b].timestamp, startIndex = a, endIndex = b,
            distance = distance, ascent = elevation.ascent, descent = elevation.descent, maxSpeed = maxSpeed,
            startAltitude = p[a].altitude, endAltitude = p[b].altitude,
        )
    }
}

/** Wertet die Punkte eines Tages aus: Abschnitte erkennen, dann Pisten und Lifte zuordnen. */
class DayAnalyzer(
    val tuning: SegmentTuning = SegmentTuning.standard,
    /** Liefert das Skigebiet zu den Punkten (oder null, dann ohne Zuordnung). */
    val resortFor: (List<TrackPoint>) -> Resort? = { null },
    /** Geländemodell für die Höhe aus dem GPS (null = ohne). */
    val terrain: com.greg.skitracker.core.geo.ElevationModel? = null,
) {
    /** Höhe nachträglich geprüft. Überall diesen Weg nehmen: Ohne Gelände käme für denselben Tag eine andere Höhe heraus. */
    fun vertical(points: List<TrackPoint>): VerticalReanalysis.Result = VerticalReanalysis.analyze(points, terrain = terrain)

    data class Result(
        val segments: List<Segment>,
        val resortID: String? = null,
        /** Zeiträume mit Höhe aus dem GPS (Barometer unplausibel oder fehlend) */
        val altitudeSpans: List<VerticalReanalysis.Span> = emptyList(),
        /** Höhenmeter des Tages neu (bergauf, bergab), wenn nachträglich Höhen ersetzt wurden */
        val correctedElevation: Pair<Double, Double>? = null,
        /** Punkte nach der Höhenprüfung (Höhe ggf. ersetzt) */
        val points: List<TrackPoint> = emptyList(),
    )

    fun analyze(input: List<TrackPoint>): Result {
        val vertical = vertical(input)
        val points = vertical.points
        val segments = SegmentDetector.detect(points, tuning)
        fun elevation(s: List<Segment>) = if (vertical.corrected) elevation(points, tuning, segments = s) else null
        val resort = resortFor(points)
        if (resort == null) {
            val joined = LiftStops(emptyList()).apply(segments, points, tuning)
            return Result(joined, null, vertical.spans, elevation(joined), points)
        }
        var s: List<Segment> = excludeTravel(segments, points, resort)
        s = LiftStops(resort.lifts).apply(s, points, tuning)
        s = DownhillRides(resort.lifts).apply(s, points, tuning)
        return Result(match(s, points, resort), resort.id, vertical.spans, elevation(s), points)
    }

    /** Zuordnung einer fertigen Abfahrt während der Aufnahme. Gilt nur bis zu diesem Ende: Nach einem kurzen Halt
     *  kann dieselbe Abfahrt weitergehen. */
    data class FinishedRun(val end: Time, val matches: List<ElementMatch>)

    companion object {
        /**
         * Abschnitte des laufenden Tages. Höhe aus dem GPS wird vorher geglättet wie am Tagesende, sonst teilt ihr
         * Rauschen Lifte bei gedrosseltem GPS in mehrere.
         */
        fun liveSegments(
            input: List<TrackPoint>, tuning: SegmentTuning = SegmentTuning.standard, downhill: DownhillRides? = null, stops: LiftStops? = null,
        ): List<Segment> {
            val points = if (input.any { it.altitudeSource == AltitudeSource.GPS }) VerticalReanalysis.analyze(input, checksBarometer = false).points else input
            val detected = SegmentDetector.detect(points, tuning)
            val segments = stops?.apply(detected, points, tuning) ?: detected
            return downhill?.apply(segments, points, tuning) ?: segments
        }

        /** Was überwiegend außerhalb des Skigebiets liegt, war An- oder Heimreise: keine Abfahrt und kein Lift. */
        fun excludeTravel(segments: List<Segment>, points: List<TrackPoint>, resort: Resort): List<Segment> = segments.map { s ->
            if (s.kind != SegmentKind.RUN && s.kind != SegmentKind.LIFT) return@map s
            val inside = (s.startIndex..s.endIndex).count { resort.manifest.contains(points[it].coordinate) }
            if (inside * 2 < s.endIndex - s.startIndex + 1) s.copy(kind = SegmentKind.OTHER) else s
        }

        /** Zeit und Tempo je Teil, für Bestwerte pro Piste. */
        private fun withTiming(m: ElementMatch, points: List<TrackPoint>): ElementMatch {
            val lo = max(m.startIndex, 0)
            val hi = min(m.endIndex, points.size - 1)
            if (hi < lo) return m
            val maxSpeed = if (hi - lo >= 2) {
                (lo + 1..hi - 1).maxOf { minOf(points[it - 1].speed, points[it].speed, points[it + 1].speed) }
            } else {
                (lo..hi).maxOf { points[it].speed }
            }
            return m.copy(duration = points[hi].timestamp - points[lo].timestamp, maxSpeed = maxSpeed)
        }

        /** Ordnet Abfahrten Pisten und Liftfahrten Lifte zu. */
        fun match(input: List<Segment>, points: List<TrackPoint>, resort: Resort): List<Segment> {
            val pistes = MapMatcher.pistes(resort)
            val lifts = MapMatcher.lifts(resort)
            return input.map { s ->
                val range = s.startIndex..s.endIndex
                val matches = when (s.kind) {
                    SegmentKind.RUN -> pistes.match(points, range)
                    SegmentKind.LIFT -> lifts.match(points, range)
                    else -> null
                }
                s.copy(matches = matches?.map { m -> withTiming(m, points) })
            }
        }

        /** Während der Aufnahme: nur fertige Abfahrten, die noch keine Zuordnung haben. Die laufende bleibt offen
         *  (`matches == null`), sonst stünde sie nach den ersten Metern auf der falschen Piste. */
        fun matchFinishedRuns(
            segments: List<Segment>, known: Map<Time, FinishedRun>, points: List<TrackPoint>, resort: Resort,
        ): Map<Time, FinishedRun> {
            val new = segments.dropLast(1).filter { it.kind == SegmentKind.RUN && known[it.start]?.end != it.end && it.endIndex < points.size }
            if (new.isEmpty()) return known
            return known + match(new, points, resort).associate { it.start to FinishedRun(it.end, it.matches ?: emptyList()) }
        }

        /** Nach einer Korrektur von Hand: nur geänderte Abschnitte neu zuordnen. */
        fun rematch(edited: List<Segment>, original: List<Segment>, points: List<TrackPoint>, resort: Resort): List<Segment> {
            val last = edited.lastOrNull() ?: return edited
            if (last.endIndex >= points.size) return edited
            val changed = edited.zip(original).filter { it.first.kind != it.second.kind }.map { it.first }
            val matched = match(changed, points, resort)
            return edited.map { s -> matched.firstOrNull { it.startIndex == s.startIndex } ?: s }
        }

        /** Bei Änderungen an Erkennung, Zuordnung oder Skigebietsdaten erhöhen (wie iOS). 5: Höhe nachträglich geprüft.
         *  6: Talfahrten mit einer Kabinenbahn sind Liftfahrten ([DownhillRides]), Autofahrten weder Lift noch Abfahrt.
         *  7: Bleibt ein Lift unterwegs stehen, ist es eine Liftfahrt ([LiftStops]).
         *  8: Höhe aus dem GPS vom Geländemodell gestützt, Höhenmeter des Tages aus der geprüften Höhe.
         *  9: Strecke in GPS-Löchern durch die Luftlinie begrenzt ([GapDistance]).
         *  16: Höchsttempo des Tages ist das der schnellsten Abfahrt.
         *  17: Unmögliche Sprünge der GPS-Höhe herausgerechnet ([VerticalReanalysis.withoutJumps]).
         *  18: Lift bei schlechtem Empfang auch nach kurzer Störung eine Fahrt ([LiftStops]), ungenaue GPS-Höhe beim Anstehen zählt nicht. */
        const val VERSION = 18

        /** Gemeldete Höhengenauigkeit, ab der die GPS-Höhe im Warten nicht zählt, m. */
        const val POOR_WAITING_ACCURACY = 15.0

        /** Höhenmeter (bergauf, bergab) aus den Punkten, mit der Hysterese der jeweiligen Höhenquelle. Mit [segments] zählt eine GPS-Höhe
         *  schlechter als [POOR_WAITING_ACCURACY] beim Anstehen und in Pausen nicht: Der Ort wandert, und das Stehen sieht nach Bewegung aus. */
        fun elevation(
            points: List<TrackPoint>, tuning: SegmentTuning, vertical: VerticalTuning = VerticalTuning.standard, segments: List<Segment> = emptyList(),
        ): Pair<Double, Double> {
            val waiting = BooleanArray(points.size)
            for (s in segments) if (s.kind == SegmentKind.QUEUE || s.kind == SegmentKind.PAUSE) waiting.fill(true, s.startIndex, s.endIndex + 1)
            val counter = ElevationCounter()
            var accuracy: Double? = null   // Stand-Punkte haben keine eigene
            for ((i, p) in points.withIndex()) {
                accuracy = p.gpsVerticalAccuracy ?: accuracy
                // Wie live: Im Stand wandert die GPS-Höhe nur, eine Stunde Hütte brächte bis zu 300 m. Echte Änderungen zählen beim nächsten Punkt in Bewegung.
                if (p.altitudeSource == AltitudeSource.GPS &&
                    (!vertical.isMoving(p.speed) || waiting[i] && (accuracy ?: vertical.unknownVerticalAccuracy) > POOR_WAITING_ACCURACY)) continue
                val h = if (p.altitudeSource == AltitudeSource.GPS) max(vertical.gpsHysteresis(accuracy), tuning.altitudeHysteresis) else tuning.altitudeHysteresis
                counter.add(p.altitude, h)
            }
            return counter.ascent to counter.descent
        }
    }
}
